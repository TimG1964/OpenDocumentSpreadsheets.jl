# The text of a sheet's cells, each distinct string held once.
#
# A `CellData` holds its text (a string's, an error's, a currency code) and its formula as
# indices into its sheet's `TextPool`, so that the cell is a plain bits value: a run of cells
# costs no heap object and nothing for the GC to trace, and a string repeated down a column
# is stored once. Index 0 is `nothing`. An edit's intern deduplicates, so equal text has an
# equal index and two `CellData` with the same content are `===`, as they were when they held
# the strings themselves. Text added in bulk that is nearly all different (a read,
# `_intern_read!`; a table written, `_bulk_text`) is not looked up, so there a repeat can
# have its own index: the cells then differ only in being kept as separate runs.

const NO_TEXT = UInt32(0)

"""
    TextPool(; dedup = true)

The strings of a sheet's cells. `intern!` gives a string's index, adding it if it is new;
`pooltext` gives the string at an index (`nothing` at 0). Without `dedup`, every intern adds
an entry: a scratch pool for one cell at a time (the streaming writer).
"""
mutable struct TextPool
    strings::Vector{String}
    index::Dict{String,UInt32}
    dedup::Bool
    base::Int        # its length when last read or compacted (see `_maybe_compact!`)
    indexed::Bool    # whether `index` holds every string (it is dropped after a read: `_drop_index!`)
end
TextPool(; dedup::Bool=true) = TextPool(String[], Dict{String,UInt32}(), dedup, 0, true)

Base.length(p::TextPool) = length(p.strings)
function Base.copy(p::TextPool)
    return TextPool(copy(p.strings), copy(p.index), p.dedup, p.base, p.indexed)
end
Base.show(io::IO, p::TextPool) = print(io, "TextPool(", length(p.strings), " strings)")

@inline pooltext(p::TextPool, i::UInt32) = i == NO_TEXT ? nothing : @inbounds p.strings[i]

intern!(::TextPool, ::Nothing) = NO_TEXT
# A `SubString` is looked up without being copied: only a string the pool hasn't seen is made.
function intern!(p::TextPool, s::AbstractString)::UInt32
    if p.dedup
        p.indexed || _rebuild_index!(p)
        i = get(p.index, s, NO_TEXT)
        i == NO_TEXT || return i
    end
    length(p.strings) >= typemax(UInt32) - 1 &&
        throw(ODSError("A sheet holds too many different texts."))
    t = s isa String ? s : String(s)
    push!(p.strings, t)
    i = UInt32(length(p.strings))
    p.dedup && (p.index[t] = i)
    return i
end

# A read sheet's pool keeps only its strings: the lookup table costs about as much again for
# text that is all different, and is needed only when an edit adds text. It is rebuilt then.
_drop_index!(p::TextPool) = (p.index=Dict{String,UInt32}(); p.indexed=false; p)
function _rebuild_index!(p::TextPool)
    d = Dict{String,UInt32}()
    sizehint!(d, length(p.strings))
    for (i, s) in enumerate(p.strings)
        get!(d, s, UInt32(i))
    end
    p.index = d
    p.indexed = true
    return p
end

# Empties a scratch pool.
function _reset!(p::TextPool)
    empty!(p.strings)
    empty!(p.index)
    p.indexed = true
    return p
end

# The index of text `i` of pool `from` in pool `to`.
@inline _move_text(to::TextPool, from::TextPool, i::UInt32) =
    to === from ? i : intern!(to, pooltext(from, i))
const _NO_POOL = TextPool()    # for writing cells that hold no text
