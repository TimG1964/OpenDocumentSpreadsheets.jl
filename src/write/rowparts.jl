# Where the cells of an original row are.
#
# A patched save writes an edited row again: its edited cells from the model, the rest as they
# were. It needs the place of each cell in the source, which XML.jl finds by scanning the element
# to its end, once for its extent and again to step over it, for the row and for every cell. Here
# a row is read once, with the byte scanner's functions (src/model/sheetscan.jl), into a list that
# both row writers use (`_write_edited_row!`, `_write_row_mapped!`). A row that the scanner can't
# step over (`_ScanFallback`) is read by XML.jl instead, into the same list, before any of it is
# written.

# A child element of a row: its place in the source, and the columns it covers (0: not a cell).
struct _RowPart
    first::Int
    last::Int
    count::Int
end

# A row element. One is reused for every row of a save (`_PatchState.row`).
mutable struct _RowParts
    parts::Vector{_RowPart}
    first::Int                 # its place in the source
    last::Int
    tagend::Int                # the `>` of its start tag
    selfclosing::Bool
    default::Bool              # it has a default cell style
    repeated::Bool             # it has a repeat count
    attrs::Vector{NTuple{2,UnitRange{Int}}}   # scratch: a start tag's attributes
end

function _RowParts()
    return _RowParts(_RowPart[], 0, 0, 0, false, false, false, NTuple{2,UnitRange{Int}}[])
end

# The columns the row's cells cover.
function _row_extent(p::_RowParts)
    return sum(x -> x.count, p.parts; init=0)
end

# The columns a cell covers, from its start tag's attributes: as `_attr_int` counts them.
function _scan_repeat(s::String, attrs::Vector{NTuple{2,UnitRange{Int}}})
    for (name, value) in attrs
        _seq(s, name, "table:number-columns-repeated") || continue
        v = SubString(s, first(value), prevind(s, last(value) + 1))
        return max(1, _file_count(v, 1, 0, SheetCore.MAX_ROWS))
    end
    return 1
end

# Reads the row element at `start` into `p`.
function _scan_row_parts!(p::_RowParts, s::String, start::Int)
    empty!(p.parts)
    _, stop, selfclosing = _stag!(p.attrs, s, start)
    p.first = start
    p.tagend = stop
    p.selfclosing = selfclosing
    p.default = any(a -> _seq(s, a[1], "table:default-cell-style-name"), p.attrs)
    p.repeated = any(a -> _seq(s, a[1], "table:number-rows-repeated"), p.attrs)
    if selfclosing
        p.last = stop
        return nothing
    end
    j = stop + 1
    while true
        j = _sfind(s, UInt8('<'), j)
        j == 0 && throw(_ScanFallback())
        b = _sbyte(s, j + 1)
        if b == UInt8('/')                        # </table:table-row>
            p.last = _sfind(s, UInt8('>'), j)
            p.last == 0 && throw(_ScanFallback())
            return nothing
        elseif b == UInt8('!') || b == UInt8('?')
            j = _sskip_special(s, j)
            continue
        end
        name, cstop, cempty = _stag!(p.attrs, s, j)
        iscell = _seq(s, name, _SCELL) || _seq(s, name, _SCOVERED)
        count = iscell ? _scan_repeat(s, p.attrs) : 0
        next = cempty ? cstop + 1 : _sskip_content(s, cstop + 1)
        push!(p.parts, _RowPart(j, next - 1, count))
        j = next
    end
end

# The same, for the row element at the cursor `ch`, by XML.jl.
function _cursor_row_parts!(p::_RowParts, s::String, ch::XML.Cursor)
    empty!(p.parts)
    ln = XML.LazyNode(ch)
    sp = XML.sourcespan(ln)
    text = SubString(s, first(sp), last(sp))
    e = _start_tag_end(text)
    names = first.(_raw_attrs(text))
    p.first = first(sp)
    p.last = last(sp)
    p.tagend = first(sp) - 1 + e
    p.selfclosing = text[prevind(text, e)] == '/'
    p.default = "table:default-cell-style-name" in names
    p.repeated = "table:number-rows-repeated" in names
    c = XML.Cursor(ln)
    XML.next!(c)
    XML.for_each_child!(c) do g
        XML.nodetype(g) === XML.Element || return nothing
        gs = XML.sourcespan(XML.LazyNode(g))
        t = XML.tag(g)
        count = if t == _SCELL || t == _SCOVERED
            celltext = SubString(s, first(gs), last(gs))
            max(1, _attr_int(celltext, "table:number-columns-repeated", 1))
        else
            0
        end
        push!(p.parts, _RowPart(first(gs), last(gs), count))
        return XML.skip_element!(g)
    end
    return nothing
end

# The start of the next element from `i` (past text, comments and processing instructions), or 0
# if the scanner can't tell.
function _next_element(s::String, i::Int)
    try
        while true
            i = _sfind(s, UInt8('<'), i)
            i == 0 && return 0
            b = _sbyte(s, i + 1)
            b == UInt8('/') && return 0
            (b == UInt8('!') || b == UInt8('?')) || return i
            i = _sskip_special(s, i)
        end
    catch e
        e isa _ScanFallback || rethrow()
        return 0
    end
end

# The start of the element at the cursor `ch`. `after` is where the element before it ends, or 0
# when that isn't known: XML.jl then finds the start, scanning the element to its end.
function _element_start(s::String, ch::XML.Cursor, after::Int)
    i = after > 0 ? _next_element(s, after) : 0
    return i > 0 ? i : first(XML.sourcespan(XML.LazyNode(ch)))
end

# Reads the row element at the cursor `ch` into `p`, and returns `p`.
function _read_row_parts!(p::_RowParts, s::String, ch::XML.Cursor, after::Int)
    start = _element_start(s, ch, after)
    try
        _scan_row_parts!(p, s, start)
    catch e
        e isa _ScanFallback || rethrow()
        _cursor_row_parts!(p, s, ch)
    end
    return p
end
