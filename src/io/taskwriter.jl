# Writing into a zip from a task of its own, so that making a part's XML and compressing it overlap.
#
# Compressing is most of the time a large file takes to write. The design is that of XLSX.jl's
# src/streamwrite.jl (MIT License, Copyright (c) 2018-2026 Felipe Noronha Tavares and other
# contributors): full buffers go through a `Channel` to one task, which alone writes to the zip, and
# come back to be filled again.

const _BUFFER_SIZE = 1 << 20
const _MAX_BUFFERS = 4         # one being filled, two waiting, one being compressed

"""
    _TaskWriter(dest)

An `IO` that writes to `dest` from a task of its own. The task is started by the first full buffer
(`_BUFFER_SIZE` bytes), if Julia has a thread for it, so a small part is written directly.

Use it through `_with_task(f, dest)`, which ends the task. Until then `dest` must be left alone. At
most `_MAX_BUFFERS` buffers are made, the caller's own included: the caller waits when they are all
in use. An error in the task is raised in the caller as it is, at its next write or at the end.
"""
mutable struct _TaskWriter <: IO
    dest::IO
    pipe::Channel{Vector{UInt8}}
    free::Channel{Vector{UInt8}}      # buffers written, to fill again
    task::Union{Nothing,Task}
    made::Int                         # buffers made, the caller's included
    error::Union{Nothing,Exception}
end

function _TaskWriter(dest::IO)
    pipe = Channel{Vector{UInt8}}(_MAX_BUFFERS - 2)
    free = Channel{Vector{UInt8}}(_MAX_BUFFERS)
    return _TaskWriter(dest, pipe, free, nothing, 1, nothing)
end

Base.isopen(w::_TaskWriter) = isopen(w.dest)
Base.iswritable(::_TaskWriter) = true
Base.isreadable(::_TaskWriter) = false

# Runs `f(io)` with `io` a `_TaskWriter` over `dest`. The task has ended when this returns or throws.
function _with_task(f, dest::IO)
    w = _TaskWriter(dest)
    try
        f(w)
    finally
        close(w.pipe)
        w.task === nothing || wait(w.task)
    end
    w.error === nothing || throw(w.error)
    return nothing
end

# Whether what is written goes to the task: it is running, or `n` bytes are enough to start it.
function _uses_task!(w::_TaskWriter, n::Integer)
    w.task === nothing || return true
    n >= _BUFFER_SIZE || return false
    Threads.nthreads(:default) + Threads.nthreads(:interactive) > 1 || return false
    w.task = Threads.@spawn _write_buffers(w)
    return true
end

# The task. After an error the channels are closed with it: that raises it in a caller that is
# waiting for one of them, or that uses one later.
function _write_buffers(w::_TaskWriter)
    try
        for v in w.pipe
            write(w.dest, v)
            put!(w.free, v)
        end
    catch e
        w.error = e
        close(w.pipe, e)
        close(w.free, e)
    end
    return nothing
end

# A buffer to fill: one that was written, or a new one while there are few.
function _spare_buffer!(w::_TaskWriter)
    if !isready(w.free) && w.made < _MAX_BUFFERS
        w.made += 1
        return sizehint!(UInt8[], _BUFFER_SIZE + _BUFFER_SIZE >> 4)
    end
    return take!(w.free)
end

# Writes the caller's buffer `v` to `dest`, and returns a buffer to use in its place (its contents
# are not kept): `v` itself, unless it went to a task.
function _pass_on!(dest::IO, v::Vector{UInt8})
    write(dest, v)
    return v
end
function _pass_on!(w::_TaskWriter, v::Vector{UInt8})
    if !_uses_task!(w, length(v))
        write(w.dest, v)
        return v
    end
    put!(w.pipe, v)
    return _spare_buffer!(w)
end

function Base.unsafe_write(w::_TaskWriter, p::Ptr{UInt8}, n::UInt)
    _uses_task!(w, n) || return unsafe_write(w.dest, p, n)
    done = 0
    while done < n
        k = min(Int(n) - done, _BUFFER_SIZE)
        v = resize!(_spare_buffer!(w), k)
        GC.@preserve v unsafe_copyto!(pointer(v), p + done, k)
        put!(w.pipe, v)
        done += k
    end
    return Int(n)
end
function Base.write(w::_TaskWriter, b::UInt8)
    return write(w, Ref(b))
end
