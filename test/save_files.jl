# Saving what the tests make (see `SAVE_FILES` in runtests.jl).
#
# With `SAVE_FILES` on, the test files are included through `saving`, which wraps each call of a
# function in `SAVING` so that `outdir` gets, named for the testset that made it:
#
# - each file the package writes, to a path or to an `IO`, as soon as it is written;
# - each workbook a test holds that can be saved, as it is when its outermost testset ends.
#
# So a test needs no code of its own for this. A file the same as one its testset has saved already is
# left out. Files the tests put together themselves, as input for the package to read, aren't saved:
# many are broken on purpose. Nor are workbooks opened only for reading.

# The functions that make a workbook or write a file.
const SAVING = (:newods, :openods, :writeods, :saveods, :writetable, :streamods)

const outfile_counter = Ref(0)
const saved_outfiles = Set{Tuple{String,UInt}}()    # testset and contents
const unsaved_workbooks = Tuple{ODSFile,String}[]   # and the testset that made each
const failed_saves = String[]

function current_testset_label()
    ts = Test.get_testset()
    return ts === nothing ? "untitled" : strip(ts.description)
end

function sanitize_filename(s::AbstractString)
    return first(replace(s, r"[^A-Za-z0-9_-]" => "_"), 80)
end

# A hash of what a file holds, without the properties that say when it was saved.
function _contents_hash(bytes::Vector{UInt8})
    startswith(String(bytes[1:min(end, 2)]), "PK") || return hash(bytes)
    r = ZipArchives.ZipReader(bytes)
    return hash([
        (ZipArchives.zip_name(r, i), ZipArchives.zip_stored_crc32(r, i)) for
        i in 1:ZipArchives.zip_nentries(r) if ZipArchives.zip_name(r, i) != "meta.xml"
    ])
end

function _save_bytes(bytes::Vector{UInt8}, ext::AbstractString, label::AbstractString)
    key = (String(label), _contents_hash(bytes))
    key in saved_outfiles && return nothing
    push!(saved_outfiles, key)
    n = lpad(outfile_counter[] += 1, 4, '0')
    write(joinpath(outdir, "outfile_$(n)_$(sanitize_filename(label))$ext"), bytes)
    return nothing
end

save_outfile(name::AbstractString) =   # keeps ".ods", ".fods", ".ots"
    _save_bytes(read(name), splitext(name)[2], current_testset_label())

function save_outfile(io::IO)
    pos = position(io)
    seekstart(io)
    bytes = read(io)
    seek(io, pos)
    return _save_bytes(bytes, ".ods", current_testset_label())
end

function save_outfile(xf::ODSFile, label=current_testset_label())
    io = IOBuffer()
    writeods(io, xf)
    return _save_bytes(take!(io), ".ods", label)
end

# A function of `SAVING`, called as itself, that saves what it makes or writes.
struct Saving{F}
    f::F
end
function (s::Saving)(args...; kw...)
    result = s.f(args...; kw...)
    _keep_workbook(result)
    # the file written is the first argument, after the function of a `do` block
    target = first(Iterators.dropwhile(a -> a isa Function, args), 1)
    if !isempty(target)
        reads = s.f === openods && !occursin('w', string(get(kw, :mode, "r")))
        done = s.f !== openods || first(args) isa Function
        !reads && done && _keep_file(only(target))
    end
    return result
end

function _keep_workbook(xf::ODSFile)
    xf.writable || return nothing
    any(((held, _),) -> held === xf, unsaved_workbooks) ||
        push!(unsaved_workbooks, (xf, current_testset_label()))
    return nothing
end
_keep_workbook(_) = nothing

_keep_file(path::AbstractString) = isfile(path) && save_outfile(path)
_keep_file(xf::ODSFile) = _keep_file(xf.source)   # `saveods`
_keep_file(io::IOBuffer) = isreadable(io) && save_outfile(io)
_keep_file(_) = nothing

# Save the workbooks made since the last call, as they are now. One that can't be saved is
# reported at the end of the run: a test may have left it so on purpose.
function save_workbooks()
    for (xf, label) in unsaved_workbooks
        try
            save_outfile(xf, label)
        catch e
            push!(failed_saves, "$label: $(sprint(showerror, e))")
        end
    end
    empty!(unsaved_workbooks)
    return nothing
end

# What `include` does to each expression of a test file when `SAVE_FILES` is on.
function saving(ex)
    wrapped = _wrap_calls(ex)
    ex isa Expr && ex.head === :macrocall && ex.args[1] === Symbol("@testset") ||
        return wrapped
    return Expr(:block, wrapped, :(save_workbooks()))
end

_function_name(f::Symbol) = f
_function_name(f::Expr) =
    f.head === :. && f.args[end] isa QuoteNode ? f.args[end].value : nothing
_function_name(_) = nothing

_wrap_calls(x) = x
function _wrap_calls(ex::Expr)
    ex.head === :quote && return ex
    if ex.head in (:function, :(=)) && ex.args[1] isa Expr && ex.args[1].head === :call
        return Expr(ex.head, ex.args[1], map(_wrap_calls, ex.args[2:end])...)   # a definition
    end
    args = Any[_wrap_calls(a) for a in ex.args]
    if ex.head === :call && _function_name(ex.args[1]) in SAVING
        args[1] = :(Saving($(ex.args[1])))
    end
    return Expr(ex.head, args...)
end
