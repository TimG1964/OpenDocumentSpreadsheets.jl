# The formats of a sheet: what the value store leaves out.
#
# The store (`SheetStore`, model/sheetreader.jl) holds the cells with a value or formula.
# Formatting also needs:
#   - the cells without a value that have a style of their own, or are covered or span a
#     merge (stored as `CK_EMPTY` runs, apart from the store, so that the dimension, rows,
#     tables and `getdata` never see them)
#   - the columns: their column style (width), default cell style and visibility
#   - the rows: their row style (height), default cell style and visibility
# A `SheetFormats` is read the first time formatting needs it, by a pass over the sheet
# that reads only styles, so plain reads and writes never pay for it.

"""
    ColFormat(col, count, style, default, visibility)

`count` columns from `col` (`table:table-column`): the name of their column style (`""` for
none), their default cell style id (-1 for none) and their `table:visibility`.
"""
struct ColFormat
    col::Int32
    count::Int32
    style::String
    default::Int32
    visibility::String
end

"""
    RowFormat(row, count, style, default, visibility, ncells)

`count` rows from `row` (`table:table-row`): their row style name (`""` for none), default
cell style id (-1 for none; LibreOffice misreads these and never writes them, so
OpenDocumentSpreadsheets only reads them), `table:visibility`, and the number of columns their cells cover.
A column's default cell style reaches only those columns.
"""
struct RowFormat
    row::Int32
    count::Int32
    style::String
    default::Int32
    visibility::String
    ncells::Int32
end

const _VISIBLE = "visible"

_start(r::ColFormat) = Int(r.col)
_start(r::RowFormat) = Int(r.row)
_stop(r::Union{ColFormat,RowFormat}) = _start(r) + Int(r.count) - 1
function _respan(r::ColFormat, a::Integer, n::Integer)
    return ColFormat(a, n, r.style, r.default, r.visibility)
end
function _respan(r::RowFormat, a::Integer, n::Integer)
    return RowFormat(a, n, r.style, r.default, r.visibility, r.ncells)
end
_blank(::Type{ColFormat}, a::Integer, n::Integer) = ColFormat(a, n, "", -1, _VISIBLE)
_blank(::Type{RowFormat}, a::Integer, n::Integer) = RowFormat(a, n, "", -1, _VISIBLE, 0)
function _same_format(a::ColFormat, b::ColFormat)
    return a.style == b.style && a.default == b.default && a.visibility == b.visibility
end
function _same_format(a::RowFormat, b::RowFormat)
    return a.style == b.style &&
           a.default == b.default &&
           a.visibility == b.visibility &&
           a.ncells == b.ncells
end
_isblank(r::ColFormat) = isempty(r.style) && r.default < 0 && r.visibility == _VISIBLE
function _isblank(r::RowFormat)
    return isempty(r.style) && r.default < 0 && r.visibility == _VISIBLE && r.ncells == 0
end

"""
    LineGroup(first, last, depth, display)

A group of rows or columns: the lines `first:last`, its nesting depth (1 for a group no other
holds; LibreOffice allows 7), and whether it is expanded (`table:display`, false when collapsed).
Groups of a sheet nest: two either don't meet, or one holds the other.
"""
struct LineGroup
    first::Int
    last::Int
    depth::Int
    display::Bool
end

"""
    SheetFormats

The formats of a sheet that the value store leaves out:

- `cells`: the cells without a value or formula that have a style of their own (`style >= 0`),
  or are covered or span a merge (`CK_EMPTY` data; `style == -1` when they have no style)
- `cols`, `rows`: the column and row runs, from column / row 1, as the sheet defines them
- what changed since the sheet was read, for saving by patching: whether the columns
  changed (`cols_touched`), the rows whose attributes changed (`rows_touched`), and the
  blocks of cells restyled (`rects`, rows × columns)
"""
mutable struct SheetFormats
    cells::Vector{RowData}
    cols::Vector{ColFormat}
    rows::Vector{RowFormat}
    cols_touched::Bool
    rows_touched::Vector{UnitRange{Int}}
    rects::Vector{Tuple{UnitRange{Int},UnitRange{Int}}}
    # the row and column groups (`table:table-row-group`, `-column-group`), and
    # whether they changed (then a save writes the sheet's containers again)
    rowgroups::Vector{LineGroup}
    colgroups::Vector{LineGroup}
    groups_touched::Bool
    # the print titles (`table:table-header-rows`, `-columns`), or nothing
    title_rows::Union{Nothing,UnitRange{Int}}
    title_cols::Union{Nothing,UnitRange{Int}}
end
function SheetFormats()
    return SheetFormats(
        RowData[],
        ColFormat[],
        RowFormat[],
        false,
        UnitRange{Int}[],
        Tuple{UnitRange{Int},UnitRange{Int}}[],
        LineGroup[],
        LineGroup[],
        false,
        nothing,
        nothing,
    )
end

# Whether formats changed since the sheet was read.
function _formats_touched(f::SheetFormats)
    return f.cols_touched ||
           !isempty(f.rows_touched) ||
           !isempty(f.rects) ||
           f.groups_touched
end

#
# Run lists
#

# The index of the first run ending at or after `x` (length + 1 if none).
function _fmt_index(v::Vector{T}, x::Integer) where {T<:Union{ColFormat,RowFormat}}
    lo, hi = 1, length(v)
    while lo <= hi
        mid = (lo + hi) >>> 1
        if _stop(@inbounds v[mid]) < x
            lo = mid + 1
        else
            hi = mid - 1
        end
    end
    return lo
end

# The run holding `x`, or `nothing`.
function _fmt_at(v::Vector{T}, x::Integer) where {T<:Union{ColFormat,RowFormat}}
    i = _fmt_index(v, x)
    return i <= length(v) && _start(v[i]) <= x ? v[i] : nothing
end

# Appends a run, merged into the last one when they are alike.
function _push_format!(v::Vector{T}, r::T) where {T<:Union{ColFormat,RowFormat}}
    if !isempty(v) && _stop(v[end]) + 1 == _start(r) && _same_format(v[end], r)
        v[end] = _respan(v[end], _start(v[end]), Int(v[end].count) + Int(r.count))
    else
        push!(v, r)
    end
    return v
end

"""
    set_formats!(f, v::Vector{<:Union{ColFormat,RowFormat}}, a, b)

Replace the runs over `a:b` by `f(run)` (each run cut to `a:b` first), extending the list with
blank runs where it ends before `b`. Alike neighbours are merged.
"""
function set_formats!(
    f::Function, v::Vector{T}, a::Int, b::Int
) where {T<:Union{ColFormat,RowFormat}}
    stop = isempty(v) ? 0 : _stop(v[end])
    stop < b && push!(v, _blank(T, stop + 1, b - stop))
    i = _fmt_index(v, a)
    out = T[]
    j = i
    while j <= length(v) && _start(v[j]) <= b
        r = v[j]
        _start(r) < a && push!(out, _respan(r, _start(r), a - _start(r)))
        lo = max(_start(r), a)
        hi = min(_stop(r), b)
        push!(out, f(_respan(r, lo, hi - lo + 1)))
        _stop(r) > b && push!(out, _respan(r, b + 1, _stop(r) - b))
        j += 1
    end
    # merge with the neighbours
    merged = T[]
    i > 1 && push!(merged, v[i - 1])
    foreach(r -> _push_format!(merged, r), out)
    j <= length(v) && _push_format!(merged, v[j])
    lo = i > 1 ? i - 1 : i
    hi = j <= length(v) ? j : j - 1
    splice!(v, lo:hi, merged)
    return v
end

# `runs` without the columns that `vals` hold (both in column order).
function _runs_minus(runs::Vector{CellRun}, vals::Vector{CellRun})
    out = CellRun[]
    j = 1
    for r in runs
        a = Int(r.col)
        b = _lastcol(r)
        while j <= length(vals) && _lastcol(vals[j]) < a
            j += 1
        end
        k = j
        while a <= b
            if k <= length(vals) && vals[k].col <= b
                v = vals[k]
                v.col > a && push!(out, CellRun(a, Int(v.col) - a, r.data))
                a = max(a, _lastcol(v) + 1)
                k += 1
            else
                push!(out, CellRun(a, b - a + 1, r.data))
                break
            end
        end
    end
    return out
end

#
# Reading: a pass over the sheet that reads only the formats
#

# The groups and print titles being read: (depth in the XML, first line, rows?, display). The
# print titles' depth is kept negative.
const _OpenGroups = Vector{Tuple{Int,Int,Bool,Bool}}

# Starts a group, or the print titles, at the next row or column.
function _open_group!(
    f::SheetFormats, open::_OpenGroups, depth::Int, nextrow::Int, isrow::Bool, display::Bool
)
    line = isrow ? nextrow : (isempty(f.cols) ? 1 : _stop(f.cols[end]) + 1)
    push!(open, (depth, line, isrow, display))
    return nothing
end

# Ends the groups and print titles that an element at depth `d` is outside of.
function _end_groups!(f::SheetFormats, open::_OpenGroups, d::Int, nextrow::Int)
    while !isempty(open) && abs(open[end][1]) >= d
        xd, a, isrow, disp = pop!(open)
        last = isrow ? nextrow - 1 : (isempty(f.cols) ? 0 : _stop(f.cols[end]))
        last >= a || continue
        if xd < 0
            isrow ? (f.title_rows = a:last) : (f.title_cols = a:last)
        else
            depth = count(g -> g[3] == isrow && g[1] > 0, open) + 1
            push!(isrow ? f.rowgroups : f.colgroups, LineGroup(a, last, depth, disp))
        end
    end
    return nothing
end

"""
    read_formats(node, styles, store; scan) -> SheetFormats

The formats of a sheet read from the file. The formatted cells are those with a style of
their own (or covered, or spanning) that `store` holds no value for: so a cell whose value
was removed by an edit keeps its style.

They are read with the byte scanner (model/sheetscan.jl), or, when it can't step over
something in the sheet or `scan` is false, with the XML.jl cursor from the start.
"""
function read_formats(
    node::XML.LazyNode{String}, styles::StyleIndex, store::SheetStore; scan::Bool=_SCAN[]
)
    f = nothing
    if scan
        try
            f = _scan_formats(node, styles, store)
        catch e
            e isa _ScanFallback || rethrow()
        end
    end
    f === nothing && (f = _cursor_formats(node, styles, store))
    sort!(f.rowgroups; by=g -> (g.first, g.depth))
    sort!(f.colgroups; by=g -> (g.first, g.depth))
    return f
end

# With the XML.jl cursor.
function _cursor_formats(node::XML.LazyNode{String}, styles::StyleIndex, store::SheetStore)
    f = SheetFormats()
    c = XML.Cursor(node)
    XML.next!(c)                 # on table:table (depth 1)
    nextrow = 1
    runs = CellRun[]
    open = _OpenGroups()
    while XML.next!(c) !== nothing && XML.depth(c) > 1
        XML.nodetype(c) === XML.Element || continue
        d = Int(XML.depth(c))
        _end_groups!(f, open, d, nextrow)
        t = XML.tag(c)
        if t == "table:table-row-group" || t == "table:table-column-group"
            disp = true
            for (k, v) in XML.eachattribute!(c)
                k == "table:display" && (disp = v != "false")
            end
            _open_group!(f, open, d, nextrow, t == "table:table-row-group", disp)
        elseif t == "table:table-header-rows" || t == "table:table-header-columns"
            _open_group!(f, open, -d, nextrow, t == "table:table-header-rows", true)
        elseif t == "table:table-row"
            nextrow = _read_row_formats!(f, c, styles, store, nextrow, runs)
        elseif t == "table:table-column"
            _read_col_format!(f, c, styles)
        elseif t in _ROW_CONTAINERS || t in _COL_CONTAINERS
            continue             # descend
        else
            XML.skip_element!(c)
        end
    end
    _end_groups!(f, open, 0, nextrow)
    return f
end

# With the byte scanner. Throws `_ScanFallback` at what it can't step over.
function _scan_formats(node::XML.LazyNode{String}, styles::StyleIndex, store::SheetStore)
    f = SheetFormats()
    c = XML.Cursor(node)
    XML.next!(c)                          # on table:table (depth 1)
    (XML.next!(c) === nothing || XML.depth(c) <= 1) && return f
    text = XML.sourcetext(XML.LazyNode(c))   # the first child only
    s = parent(text)
    j = first(parentindices(text)[1])
    attrs = NTuple{2,UnitRange{Int}}[]
    nextrow = 1
    runs = CellRun[]
    open = _OpenGroups()
    d = 2                                 # the depth of the next element
    while true
        j = _sfind(s, UInt8('<'), j)
        j == 0 && throw(_ScanFallback())  # no end to the sheet
        b = _sbyte(s, j + 1)
        if b == UInt8('/')
            j = _sfind(s, UInt8('>'), j) + 1
            j == 1 && throw(_ScanFallback())
            d -= 1
            d == 1 && break               # </table:table>
            continue
        elseif b == UInt8('!') || b == UInt8('?')
            j = _sskip_special(s, j)
            continue
        end
        name, stop, empty = _stag!(attrs, s, j)
        j = stop + 1
        _end_groups!(f, open, d, nextrow)
        if _seq(s, name, _SROW)
            nextrow, j = _scan_row_formats!(
                f, s, attrs, stop, empty, styles, store, nextrow, runs
            )
            continue
        elseif _seq(s, name, _SCOL)
            line = _scan_line_attrs(s, attrs, styles, "table:number-columns-repeated")
            _push_col_format!(f, line)
        elseif _sname_in(s, name, _ROW_CONTAINERS) || _sname_in(s, name, _COL_CONTAINERS)
            isrow = _seq(s, name, "table:table-row-group")
            if isrow || _seq(s, name, "table:table-column-group")
                disp = true
                for (an, av) in attrs
                    _seq(s, an, "table:display") &&
                        (disp = _sattr_or_throw_value(s, av) != "false")
                end
                _open_group!(f, open, d, nextrow, isrow, disp)
            else
                isrow = _seq(s, name, "table:table-header-rows")
                (isrow || _seq(s, name, "table:table-header-columns")) &&
                    _open_group!(f, open, -d, nextrow, isrow, true)
            end
            empty || (d += 1)             # descend
            continue
        end
        empty || (j = _sskip_content(s, j))
    end
    _end_groups!(f, open, 0, nextrow)
    return f
end

# `_line_attrs`, from the attributes the scanner found.
function _scan_line_attrs(
    s::String,
    attrs::Vector{NTuple{2,UnitRange{Int}}},
    styles::StyleIndex,
    repeatkey::String,
)
    n = 1
    style = ""
    default = Int32(-1)
    vis = _VISIBLE
    for (an, av) in attrs
        if _seq(s, an, repeatkey)
            n = _file_count(_sattr_or_throw_value(s, av), 1, 1, SheetCore.MAX_ROWS)
        elseif _seq(s, an, "table:style-name")
            style = String(_sattr_or_throw_value(s, av))
        elseif _seq(s, an, "table:default-cell-style-name")
            default = style_id(styles, _sattr_or_throw_value(s, av))
        elseif _seq(s, an, "table:visibility")
            v = _sattr_or_throw_value(s, av)
            vis = v == _VISIBLE ? _VISIBLE : String(v)
        end
    end
    return n, style, default, vis
end

# The row whose start tag, ending at `stop`, has the attributes `attrs` (then used for its cells'):
# (the row after it, the index after it).
function _scan_row_formats!(
    f::SheetFormats,
    s::String,
    attrs::Vector{NTuple{2,UnitRange{Int}}},
    stop::Int,
    empty::Bool,
    styles::StyleIndex,
    store::SheetStore,
    rowno::Int,
    runs::Vector{CellRun},
)
    n, style, default, vis = _scan_line_attrs(
        s, attrs, styles, "table:number-rows-repeated"
    )
    n = min(n, SheetCore.MAX_ROWS - rowno + 1)
    j = stop + 1
    n <= 0 && return rowno, (empty ? j : _sskip_content(s, j))
    empty!(runs)
    col = 1
    while !empty
        j = _sfind(s, UInt8('<'), j)
        j == 0 && throw(_ScanFallback())
        b = _sbyte(s, j + 1)
        if b == UInt8('/')                # </table:table-row>
            j = _sfind(s, UInt8('>'), j) + 1
            j == 1 && throw(_ScanFallback())
            break
        elseif b == UInt8('!') || b == UInt8('?')
            j = _sskip_special(s, j)
            continue
        end
        name, cstop, cempty = _stag!(attrs, s, j)
        covered = _seq(s, name, _SCOVERED)
        if covered || _seq(s, name, _SCELL)
            k = 1
            id = Int32(-1)
            cs = 1
            rs = 1
            for (an, av) in attrs
                if _seq(s, an, "table:style-name")
                    id = style_id(styles, _sattr_or_throw_value(s, av))
                elseif _seq(s, an, "table:number-columns-repeated")
                    k = _scan_count(s, av)
                elseif _seq(s, an, "table:number-columns-spanned")
                    cs = _scan_count(s, av)
                elseif _seq(s, an, "table:number-rows-spanned")
                    rs = _scan_count(s, av)
                end
            end
            col = _push_format_cell!(runs, col, k, id, covered, cs, rs)
        end
        j = cempty ? cstop + 1 : _sskip_content(s, cstop + 1)
    end
    _push_row_format!(f, RowFormat(rowno, n, style, default, vis, col - 1), runs, store)
    return rowno + n, j
end

# A cell's repeat count or span.
function _scan_count(s::String, range::UnitRange{Int})
    return _file_count(_sattr_or_throw_value(s, range), 1, 1, SheetCore.MAX_ROWS)
end

# (repeat, style name, default cell style id, visibility) of a table:table-column or -row.
function _line_attrs(c, styles::StyleIndex, repeatkey::AbstractString)
    n = 1
    style = ""
    default = Int32(-1)
    vis = _VISIBLE
    for (k, v) in XML.eachattribute!(c)
        if k == repeatkey
            n = _file_count(v, 1, 1, SheetCore.MAX_ROWS)
        elseif k == "table:style-name"
            style = String(v)
        elseif k == "table:default-cell-style-name"
            default = style_id(styles, v)
        elseif k == "table:visibility"
            vis = v == _VISIBLE ? _VISIBLE : String(v)
        end
    end
    return n, style, default, vis
end

function _read_col_format!(f::SheetFormats, c, styles::StyleIndex)
    _push_col_format!(f, _line_attrs(c, styles, "table:number-columns-repeated"))
    XML.skip_element!(c)
    return nothing
end

# Adds the columns whose attributes are `line` (`_line_attrs`).
function _push_col_format!(f::SheetFormats, line::Tuple{Int,String,Int32,String})
    n, style, default, vis = line
    first = isempty(f.cols) ? 1 : _stop(f.cols[end]) + 1
    n = clamp(n, 0, SheetCore.MAX_COLS - first + 1)
    n > 0 && _push_format!(f.cols, ColFormat(first, n, style, default, vis))
    return nothing
end

# Adds `k` cells from column `col` to a row's `runs` if they are formatted (a style of their own,
# covered, or spanning): the column after them.
function _push_format_cell!(
    runs::Vector{CellRun}, col::Int, k::Int, style::Int32, covered::Bool, cs::Int, rs::Int
)
    k = min(k, SheetCore.MAX_COLS - col + 1)
    k > 0 || return col
    if style >= 0 || covered || cs > 1 || rs > 1
        flags = covered ? F_COVERED : 0x00
        data = CellData(CK_EMPTY, flags, style, UInt64(0), NO_TEXT, NO_TEXT, cs, rs)
        push!(runs, CellRun(col, k, data))
    end
    return col + k
end

# Adds the rows `r`, with their formatted cells `runs`.
function _push_row_format!(
    f::SheetFormats, r::RowFormat, runs::Vector{CellRun}, store::SheetStore
)
    _push_format!(f.rows, r)
    isempty(runs) || _add_format_rows!(f.cells, Int(r.row), Int(r.count), runs, store)
    return nothing
end

function _read_row_formats!(
    f::SheetFormats,
    c,
    styles::StyleIndex,
    store::SheetStore,
    rowno::Int,
    runs::Vector{CellRun},
)
    n, style, default, vis = _line_attrs(c, styles, "table:number-rows-repeated")
    n = min(n, SheetCore.MAX_ROWS - rowno + 1)
    n <= 0 && (XML.skip_element!(c); return rowno)
    empty!(runs)
    col = 1
    XML.for_each_child!(c) do ch
        XML.nodetype(ch) === XML.Element || return nothing
        t = XML.tag(ch)
        covered = t == "table:covered-table-cell"
        if covered || t == "table:table-cell"
            k = 1
            s = Int32(-1)
            cs = 1
            rs = 1
            for (key, v) in XML.eachattribute!(ch)
                if key == "table:number-columns-repeated"
                    k = _file_count(v, 1, 1, SheetCore.MAX_ROWS)
                elseif key == "table:style-name"
                    s = style_id(styles, v)
                elseif key == "table:number-columns-spanned"
                    cs = _file_count(v, 1, 1, SheetCore.MAX_ROWS)
                elseif key == "table:number-rows-spanned"
                    rs = _file_count(v, 1, 1, SheetCore.MAX_ROWS)
                end
            end
            col = _push_format_cell!(runs, col, k, s, covered, cs, rs)
        end
        return XML.skip_element!(ch)
    end
    _push_row_format!(f, RowFormat(rowno, n, style, default, vis, col - 1), runs, store)
    return rowno + n
end

# Adds the formatted cells `runs` of rows r0 … r0+n-1, without the cells the store holds.
function _add_format_rows!(
    cells::Vector{RowData}, r0::Int, n::Int, runs::Vector{CellRun}, store::SheetStore
)
    r1 = r0 + n - 1
    a = r0
    i = _first_row_index(store, r0)
    while a <= r1
        if i <= length(store.rows) && store.rows[i].row <= r1
            sr = store.rows[i]
            if sr.row > a
                push!(cells, RowData(a, Int(sr.row) - a, copy(runs)))
                a = Int(sr.row)
            end
            b = min(_lastrow(sr), r1)
            rest = _runs_minus(runs, sr.runs)
            isempty(rest) || push!(cells, RowData(a, b - a + 1, rest))
            a = b + 1
            i += 1
        else
            push!(cells, RowData(a, r1 - a + 1, copy(runs)))
            break
        end
    end
    return cells
end
