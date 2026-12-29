# Reading a sheet's rows from its `table:table` snapshot.
#
# A `SheetReader` walks the table with an XML.jl Cursor and yields one `RowData` per
# `table:table-row` that has content. A row keeps LibreOffice's run-length form: it carries
# its `number-rows-repeated` count, and its cells are runs (`CellRun`: first column, count
# and one `CellData`), so a value repeated over many columns or rows is stored once.
# Rows and cells that hold no value and no formula are never stored; the 1048576-row tails
# of whole-column styles therefore cost nothing.
#
# The same reader feeds the worksheet cache (every row, once), uncached reads (stopping
# after the last row needed) and the streaming `eachrow`.

"""
    CellRun(col, count, data)

`count` adjacent cells of a row, from column `col`, all holding `data`.
"""
struct CellRun
    col::Int32
    count::Int32
    data::CellData
end

"""
    RowData(row, count, runs)

`count` identical rows from row `row` (`number-rows-repeated`), whose cells with content
are the `runs`, in column order.
"""
struct RowData
    row::Int32
    count::Int32
    runs::Vector{CellRun}
end

@inline _lastcol(r::CellRun) = Int(r.col) + Int(r.count) - 1
@inline _lastrow(r::RowData) = Int(r.row) + Int(r.count) - 1

# The run holding column `col`, or `nothing`.
function _run_at(runs::Vector{CellRun}, col::Integer)
    lo, hi = 1, length(runs)
    while lo <= hi
        mid = (lo + hi) >>> 1
        @inbounds r = runs[mid]
        if col < r.col
            hi = mid - 1
        elseif col > _lastcol(r)
            lo = mid + 1
        else
            return r
        end
    end
    return nothing
end

"""
    ColRun(col, count, default_style, visible)

`count` columns from `col` (`table:table-column`, with `number-columns-repeated`), with their
`table:default-cell-style-name` as a style id and their visibility.
"""
struct ColRun
    col::Int32
    count::Int32
    default_style::Int32      # -1: none
    visible::Bool
end

const _ROW_CONTAINERS = (
    "table:table-rows", "table:table-header-rows", "table:table-row-group"
)
const _COL_CONTAINERS = (
    "table:table-columns", "table:table-header-columns", "table:table-column-group"
)

"""
    ArrayArea(range::CellRange, spill=false)

The area of an array formula: `start` is the cell that holds the formula. `spill` is whether it is one
that spills (LibreOffice 27.2's `loext:spill`): LibreOffice fits its area to the results, and the area here
is the one it had when it was saved, which earlier versions fill.
"""
struct ArrayArea
    start::CellRef
    stop::CellRef
    spill::Bool
end
ArrayArea(r::CellRange, spill::Bool=false) = ArrayArea(r.start, r.stop, spill)
_range(a::ArrayArea) = CellRange(a.start, a.stop)
Base.print(io::IO, a::ArrayArea) = print(io, _range(a))

"""
    SheetReader(node::XML.LazyNode, styles::StyleIndex; skip_before=1, stop_after=MAX_ROWS,
                cols=1:MAX_COLS, scan=_SCAN[])

A pull reader over one sheet. `next_row!` gives its rows with content in order. Rows
before `skip_before` are skipped without reading their cells; reading ends once a row
starts after `stop_after`.

With `scan` (the default), rows are read by the byte scanner (src/model/sheetscan.jl),
which hands what it doesn't read itself to the XML.jl cursor walk below.

`cols` are the columns wanted. The scanner reads only the cells in them, and steps over the rest.
A row with content only in other columns is still given, with one of those cells, so that the same
rows are given whatever `cols` is. Rows can have cells outside `cols`, and the merges and array
formulas outside them are left out. (The cursor walk reads every column.)
"""
mutable struct SheetReader
    node::XML.LazyNode{String}
    c::XML.Cursor{String}
    styles::StyleIndex
    nextrow::Int                 # the row number of the next table:table-row
    cols::Vector{ColRun}
    merges::Vector{CellRange}
    arrays::Vector{ArrayArea}    # array formulas' areas
    skip_before::Int
    stop_after::Int
    wanted::UnitRange{Int}       # the columns to read
    done::Bool
    # the byte scanner: the document's text, where the next item starts, and the
    # depth of row and column containers open at that point
    scan::Bool
    src::String
    pos::Int
    depth::Int
    attrs::Vector{NTuple{2,UnitRange{Int}}}   # scratch: a start tag's attributes
    # scratch for one row
    runs::Vector{CellRun}
    text::IOBuffer
    pool::TextPool               # the text of the cells read
    ninterned::Int               # texts interned into `pool` so far (see `_intern_read!`)
end

function SheetReader(
    node::XML.LazyNode{String},
    styles::StyleIndex;
    skip_before::Integer=1,
    stop_after::Integer=SheetCore.MAX_ROWS,
    cols::AbstractUnitRange{<:Integer}=1:SheetCore.MAX_COLS,
    scan::Bool=_SCAN[],
)
    c = XML.Cursor(node)
    XML.next!(c)                 # on table:table (depth 1)
    r = SheetReader(
        node,
        c,
        styles,
        1,
        ColRun[],
        CellRange[],
        ArrayArea[],
        Int(skip_before),
        Int(stop_after),
        Int(first(cols)):Int(last(cols)),
        false,
        false,
        "",
        0,
        0,
        NTuple{2,UnitRange{Int}}[],
        CellRun[],
        IOBuffer(),
        TextPool(),
        0,
    )
    scan && _scan_start!(r)
    return r
end

# The default style of column `col`, or -1.
function _col_default(r::SheetReader, col::Integer)
    for cr in r.cols
        cr.col <= col <= cr.col + cr.count - 1 && return Int(cr.default_style)
    end
    return -1
end

"""
    next_row!(r::SheetReader) -> Union{RowData, Nothing}

The next row that has content, or `nothing` at the end of the sheet (or past `stop_after`).
"""
function next_row!(r::SheetReader)
    r.done && return nothing
    if r.scan
        mark = r.nextrow
        nmerges = length(r.merges)
        narrays = length(r.arrays)
        try
            return _scan_next_row!(r)
        catch e
            e isa _ScanFallback || rethrow()
            _scan_to_cursor!(r, mark, nmerges, narrays)
        end
    end
    c = r.c
    while true
        if XML.next!(c) === nothing || XML.depth(c) <= 1
            r.done = true
            return nothing
        end
        XML.nodetype(c) === XML.Element || continue
        t = XML.tag(c)
        if t == "table:table-row"
            row = _read_row!(r)
            row === nothing || return row
            r.done && return nothing
        elseif t == "table:table-column"
            _read_column!(r)
        elseif t in _ROW_CONTAINERS || t in _COL_CONTAINERS
            continue             # descend: next! goes into the container
        else
            XML.skip_element!(c) # named expressions, forms, shapes, scenarios, ...
        end
    end
end

function _read_column!(r::SheetReader)
    c = r.c
    count = 1
    ds = Int32(-1)
    visible = true
    for (k, v) in XML.eachattribute!(c)
        if k == "table:number-columns-repeated"
            count = _file_count(v, 1, 1, SheetCore.MAX_COLS)     # 0 or less: one column, as LibreOffice
        elseif k == "table:default-cell-style-name"
            ds = style_id(r.styles, v)
        elseif k == "table:visibility"
            visible = v == "visible"
        end
    end
    _push_column!(r, count, ds, visible)
    XML.skip_element!(c)
    return nothing
end

function _push_column!(r::SheetReader, count::Int, ds::Int32, visible::Bool)
    first = isempty(r.cols) ? 1 : Int(r.cols[end].col) + Int(r.cols[end].count)
    count = clamp(count, 0, SheetCore.MAX_COLS - first + 1)
    count > 0 && push!(r.cols, ColRun(first, count, ds, visible))
    return nothing
end

# Reads the table:table-row at the cursor; returns its RowData if it has content.
function _read_row!(r::SheetReader)
    c = r.c
    rowno = r.nextrow
    count = 1
    rowdefault = Int32(-1)
    for (k, v) in XML.eachattribute!(c)
        if k == "table:number-rows-repeated"
            count = _file_count(v, 1, 1, SheetCore.MAX_ROWS)
        elseif k == "table:default-cell-style-name"
            rowdefault = style_id(r.styles, v)
        end
    end
    rowno, count, read = _row_span!(r, count)
    r.done && return nothing
    if !read
        XML.skip_element!(c)
        return nothing
    end
    runs = r.runs
    empty!(runs)
    col = 1
    XML.@for_each_child! c ch begin
        if XML.nodetype(ch) === XML.Element
            t = XML.tag(ch)
            if t == "table:table-cell" || t == "table:covered-table-cell"
                col = _read_cell!(
                    r, ch, rowno, col, rowdefault, t == "table:covered-table-cell"
                )
            else
                XML.skip_element!(ch)
            end
        end
    end
    isempty(runs) && return nothing
    return RowData(rowno, count, copy(runs))
end

# Places a row of `count` repeats at `r.nextrow`: returns its first row number, its count
# (cut at the sheet's end) and whether its cells are to be read. Past `stop_after`, the
# reader is done.
function _row_span!(r::SheetReader, count::Int)
    rowno = r.nextrow
    count = min(count, SheetCore.MAX_ROWS - rowno + 1)
    r.nextrow = rowno + count
    if rowno > r.stop_after
        r.done = true
        return rowno, count, false
    end
    return rowno, count, !(rowno + count - 1 < r.skip_before || count <= 0)
end

const _NO_ATTR = SubString("", 1, 0)

"""
    CellAttrs

The attributes of a `table:table-cell` that the reader uses, as read by the cursor walk or
the byte scanner; values are as XML.jl reports them.
"""
struct CellAttrs
    count::Int
    style::Int32
    vtype::SubString{String}     # office:value-type
    cvtype::SubString{String}    # calcext:value-type
    value::SubString{String}
    datev::SubString{String}
    timev::SubString{String}
    boolv::SubString{String}
    strv::Union{Nothing,SubString{String}}       # views: interned into the sheet's pool
    currency::Union{Nothing,SubString{String}}
    formula::Union{Nothing,SubString{String}}
    colspan::Int
    rowspan::Int
    mcols::Int                   # an array formula's area (table:number-matrix-*-spanned); 0: none
    mrows::Int
    spill::Bool                  # an array formula that spills (loext:spill)
end

# Reads the cell at the cursor `c`, starting at column `col`; pushes its run if it has
# content. Returns the column after it.
function _read_cell!(
    r::SheetReader, c::XML.Cursor, rowno::Int, col::Int, rowdefault::Int32, covered::Bool
)
    a = _cursor_cell_attrs(r, c)
    count = min(a.count, SheetCore.MAX_COLS - col + 1)
    count <= 0 && (XML.skip_element!(c); return col)
    kind, flags, bits, text, needs_text = _cell_value(a, covered)
    if needs_text
        kind, text = _with_text(kind, text, _cell_text!(r, c))   # consumes the cell's children
    else
        XML.skip_element!(c)
    end
    return _store_cell!(r, a, rowno, col, count, rowdefault, kind, flags, bits, text)
end

function _cursor_cell_attrs(r::SheetReader, c::XML.Cursor)
    count = 1
    style = Int32(-1)
    vtype = _NO_ATTR     # office:value-type
    cvtype = _NO_ATTR    # calcext:value-type
    value = _NO_ATTR
    datev = _NO_ATTR
    timev = _NO_ATTR
    boolv = _NO_ATTR
    strv = nothing
    currency = nothing
    formula = nothing
    colspan = 1
    rowspan = 1
    mcols = 0
    mrows = 0
    spill = false
    for (k, v) in XML.eachattribute!(c)
        # by frequency in LibreOffice output
        if k == "office:value-type"
            vtype = v
        elseif k == "calcext:value-type"
            cvtype = v
        elseif k == "office:value"
            value = v
        elseif k == "table:style-name"
            style = style_id(r.styles, v)
        elseif k == "table:number-columns-repeated"
            count = _file_count(v, 1, 1, SheetCore.MAX_COLS)
        elseif k == "table:formula"
            formula = SubString(v)
        elseif k == "office:date-value"
            datev = v
        elseif k == "office:time-value"
            timev = v
        elseif k == "office:boolean-value"
            boolv = v
        elseif k == "office:string-value"
            strv = SubString(v)
        elseif k == "office:currency"
            currency = SubString(v)
        elseif k == "table:number-columns-spanned"
            colspan = _file_count(v, 1, 1, SheetCore.MAX_COLS + 1)
        elseif k == "table:number-rows-spanned"
            rowspan = _file_count(v, 1, 1, SheetCore.MAX_ROWS + 1)
        elseif k == "table:number-matrix-columns-spanned"
            mcols = _file_count(v, 1, 1, SheetCore.MAX_COLS + 1)
        elseif k == "table:number-matrix-rows-spanned"
            mrows = _file_count(v, 1, 1, SheetCore.MAX_ROWS + 1)
        elseif k == "loext:spill"
            spill = v == "true"
        end
    end
    return CellAttrs(
        count,
        style,
        vtype,
        cvtype,
        value,
        datev,
        timev,
        boolv,
        strv,
        currency,
        formula,
        colspan,
        rowspan,
        mcols,
        mrows,
        spill,
    )
end

# The cell's value from its attributes: (kind, flags, bits, text, needs_text), where
# `needs_text` asks for the text of its paragraphs.
@inline function _cell_value(a::CellAttrs, covered::Bool)
    vtype = a.vtype
    cvtype = a.cvtype
    value = a.value
    kind = CK_EMPTY
    flags = covered ? F_COVERED : 0x00
    bits = UInt64(0)
    text = nothing
    needs_text = false
    if cvtype == "error"
        kind = CK_ERROR
        needs_text = true
    elseif vtype == "float" || vtype == "percentage" || vtype == "currency"
        kind = if vtype == "float"
            CK_FLOAT
        elseif vtype == "percentage"
            CK_PERCENT
        else
            CK_CURRENCY
        end
        bits = reinterpret(UInt64, _parse_float(value))
        _is_intlike(value) && (flags |= F_INTLIKE)
        kind === CK_CURRENCY && (text = a.currency)
    elseif vtype == "date"
        d = parse_odf_date(a.datev)
        if d isa Dates.Date
            kind = CK_DATE
            bits = reinterpret(UInt64, Dates.value(d))
        elseif d isa Dates.DateTime
            kind = CK_DATETIME
            bits = reinterpret(UInt64, Dates.value(d))
        end
    elseif vtype == "time"
        ns = parse_odf_duration(a.timev)
        ns === nothing || (kind=CK_TIME; bits=reinterpret(UInt64, ns))
    elseif vtype == "boolean"
        kind = CK_BOOL
        bits = UInt64(a.boolv == "true" || a.boolv == "1")
    elseif vtype == "string"
        kind = CK_STRING
        a.strv === nothing ? (needs_text = true) : (text = a.strv)
    elseif vtype == "" || vtype == "void"
        # paragraphs without a value type are a string, as LibreOffice reads them (unless it is a formula
        # without a result, written with an empty paragraph)
        needs_text = true
    end
    return kind, flags, bits, text, needs_text
end

# The kind and text once the paragraphs' text `t` (`nothing`: no paragraph) is read.
@inline function _with_text(kind::CellKind, text, t::Union{Nothing,String})
    if kind === CK_EMPTY
        (t === nothing || isempty(t)) && return kind, text
        return CK_STRING, t
    end
    return kind, something(t, "")
end

# Stores the cell (its run, if it has content, and its merge); returns the column after it.
function _store_cell!(
    r::SheetReader,
    a::CellAttrs,
    rowno::Int,
    col::Int,
    count::Int,
    rowdefault::Int32,
    kind::CellKind,
    flags::UInt8,
    bits::UInt64,
    text,
)
    formula = a.formula
    colspan = a.colspan
    rowspan = a.rowspan
    # the effective style: the cell's own, else the row's, else the column's
    style = a.style
    if style < 0
        style = rowdefault
    end
    # As in LibreOffice: one merge, from a repeated cell's first instance (its repeats are
    # plain cells), and none that passes the sheet's end. A span is at most MAX + 1, so the
    # sums can't overflow.
    if (colspan > 1 || rowspan > 1) &&
        rowno + rowspan - 1 <= SheetCore.MAX_ROWS &&
        col + colspan - 1 <= SheetCore.MAX_COLS
        push!(
            r.merges,
            CellRange(CellRef(rowno, col), CellRef(rowno + rowspan - 1, col + colspan - 1)),
        )
    end
    # An array formula's area: its anchor has the formula and either span (the other is 1). One that spills
    # has no span when other cells were in the way: its area is then its own cell.
    if formula !== nothing && (a.mcols > 0 || a.mrows > 0 || a.spill)
        mc = max(a.mcols, 1)
        mr = max(a.mrows, 1)
        if rowno + mr - 1 <= SheetCore.MAX_ROWS && col + mc - 1 <= SheetCore.MAX_COLS
            push!(
                r.arrays,
                ArrayArea(
                    CellRef(rowno, col), CellRef(rowno + mr - 1, col + mc - 1), a.spill
                ),
            )
        end
    end
    if kind !== CK_EMPTY || formula !== nothing
        ti = _intern_read!(r, text)
        fi = _intern_read!(r, formula)
        if style >= 0
            push!(
                r.runs,
                CellRun(
                    col, count, CellData(kind, flags, style, bits, ti, fi, colspan, rowspan)
                ),
            )
        else
            _push_col_styled!(
                r,
                col,
                count,
                CellData(kind, flags, Int32(0), bits, ti, fi, colspan, rowspan),
            )
        end
    end
    return col + count
end

# Interns a text read. Once 4096 texts show that nearly all are different (9 in 10), the rest of
# the read stops looking them up: the lookups cost a hash and an insert each and find little.
# Text that repeats is still held once. (Experiment 045.)
_intern_read!(::SheetReader, ::Nothing) = NO_TEXT
function _intern_read!(r::SheetReader, s::AbstractString)
    p = r.pool
    r.ninterned += 1
    if p.dedup && r.ninterned == 4096 && length(p) > 3686
        p.dedup = false
        p.indexed = false
    end
    return intern!(p, s)
end

# Pushes a run whose style comes from the column defaults, split where those differ.
function _push_col_styled!(r::SheetReader, col::Int, count::Int, d::CellData)
    last = col + count - 1
    a = col
    while a <= last
        s = _col_default(r, a)
        b = a
        while b < last && _col_default(r, b + 1) == s
            b += 1
        end
        st = s < 0 ? Int32(0) : Int32(s)
        push!(
            r.runs,
            CellRun(
                a,
                b - a + 1,
                CellData(
                    d.kind, d.flags, st, d.bits, d.text, d.formula, d.colspan, d.rowspan
                ),
            ),
        )
        a = b + 1
    end
    return nothing
end

# The text of the cell at the cursor: its text:p / text:h paragraphs joined by
# "\n"; text:s is spaces (`text:c`, default 1), text:tab a tab, text:line-break a newline;
# spans, links and other inline elements give their text; annotations are skipped.
# Returns `nothing` when the cell has no paragraph. Consumes the cell's children.
function _cell_text!(r::SheetReader, c::XML.Cursor)
    buf = r.text
    truncate(buf, 0)
    nparas = 0
    XML.@for_each_child! c ch begin
        if XML.nodetype(ch) === XML.Element
            t = XML.tag(ch)
            if t == "text:p" || t == "text:h"
                nparas > 0 && write(buf, '\n')
                nparas += 1
                _para_text!(buf, ch)
            else
                XML.skip_element!(ch)    # office:annotation, draw:frame, ...
            end
        end
    end
    return _paragraphs_text(buf, nparas)
end

# The text written to `buf` for `nparas` paragraphs (`nothing` for none), with any CR as
# a line end.
function _paragraphs_text(buf::IOBuffer, nparas::Int)
    nparas == 0 && return nothing
    s = String(take!(buf))
    return occursin('\r', s) ? replace(s, "\r\n" => "\n", '\r' => '\n') : s
end

# (`links`: a vector that also takes each `text:a`, a URL field, as its address and text.)
function _para_text!(
    buf::IOBuffer, c::XML.Cursor, links::Union{Nothing,Vector{Tuple{String,String}}}=nothing
)
    XML.@for_each_child! c ch begin
        nt = XML.nodetype(ch)
        if nt === XML.Text || nt === XML.CData
            v = XML.value(ch)
            v === nothing || write(buf, v)
        elseif nt === XML.Element
            t = XML.tag(ch)
            if t == "text:s"
                n = 1
                for (k, v) in XML.eachattribute!(ch)
                    k == "text:c" && (n = _space_count(v))
                end
                for _ in 1:n
                    write(buf, ' ')
                end
                XML.skip_element!(ch)
            elseif t == "text:tab"
                write(buf, '\t')
                XML.skip_element!(ch)
            elseif t == "text:line-break"
                write(buf, '\n')
                XML.skip_element!(ch)
            elseif t == "office:annotation" || t == "text:note" || startswith(t, "draw:")
                XML.skip_element!(ch)
            elseif links !== nothing && t == "text:a"
                _link_text!(buf, ch, links)
            else
                _para_text!(buf, ch, links)     # text:span, text:a, text:meta, ...
            end
        end
    end
    return nothing
end

function _link_text!(buf::IOBuffer, c::XML.Cursor, links::Vector{Tuple{String,String}})
    href = ""
    for (k, v) in XML.eachattribute!(c)
        k == "xlink:href" && (href = String(v))
    end
    text = IOBuffer()
    _para_text!(text, c)
    s = String(take!(text))
    write(buf, s)
    push!(links, (href, s))
    return nothing
end

#
# The sheet store: every row with content, for the cache and for uncached range reads
#

"""
    SheetStore

The rows of a sheet that have content, as `RowData` in row order, with the column runs, the
merges, and the bounds of the content (`nothing` for a sheet without any). Edits
(`store_set!`) keep the bounds up to date when they grow them, and mark them stale when a
cell is removed; `store_dimension` recomputes stale bounds.
"""
mutable struct SheetStore
    rows::Vector{RowData}
    cols::Vector{ColRun}
    merges::Vector{CellRange}
    arrays::Vector{ArrayArea}    # array formulas' areas, by anchor
    dimension::Union{Nothing,CellRange}
    stale::Bool
    pool::TextPool               # the cells' text and formulas
end
function SheetStore(rows, cols, merges, dim; pool=TextPool())
    return SheetStore(rows, cols, merges, ArrayArea[], dim, false, pool)
end
function SheetStore(rows, cols, merges, arrays, dim; pool=TextPool())
    return SheetStore(rows, cols, merges, arrays, dim, false, pool)
end
function SheetStore()
    return SheetStore(
        RowData[], ColRun[], CellRange[], ArrayArea[], nothing, false, TextPool()
    )
end

"""
    store_dimension(s::SheetStore) -> Union{CellRange, Nothing}

The bounds of the stored cells, recomputed if edits have removed cells since.
"""
function store_dimension(s::SheetStore)
    s.stale || return s.dimension
    minc = typemax(Int)
    maxc = 0
    for rd in s.rows
        isempty(rd.runs) && continue
        minc = min(minc, Int(rd.runs[1].col))
        maxc = max(maxc, _lastcol(rd.runs[end]))
    end
    s.dimension = if isempty(s.rows)
        nothing
    else
        CellRange(CellRef(Int(s.rows[1].row), minc), CellRef(_lastrow(s.rows[end]), maxc))
    end
    s.stale = false
    return s.dimension
end

"""
    read_store(node, styles; skip_before=1, stop_after=MAX_ROWS) -> SheetStore

Read the sheet's rows with content (only those between `skip_before` and `stop_after`).
"""
function read_store(
    node::XML.LazyNode{String},
    styles::StyleIndex;
    skip_before::Integer=1,
    stop_after::Integer=SheetCore.MAX_ROWS,
)
    r = SheetReader(node, styles; skip_before, stop_after)
    rows = RowData[]
    minc = typemax(Int)
    maxc = 0
    while true
        row = next_row!(r)
        row === nothing && break
        push!(rows, row)
        minc = min(minc, Int(row.runs[1].col))
        maxc = max(maxc, _lastcol(row.runs[end]))
    end
    dim = if isempty(rows)
        nothing
    else
        CellRange(CellRef(Int(rows[1].row), minc), CellRef(_lastrow(rows[end]), maxc))
    end
    r.pool.base = length(r.pool)
    r.pool.dedup = true
    r.pool.strings = copy(r.pool.strings)     # without the spare room of its growth
    _drop_index!(r.pool)
    return SheetStore(rows, r.cols, r.merges, r.arrays, dim; pool=r.pool)
end

"""
    _compact_pool!(s::SheetStore)

Rebuild the store's pool from the text its cells use, dropping what edits replaced. Run by
the operations that rewrite every formula (line inserts and deletes, sorts, sheet copies).
"""
function _compact_pool!(s::SheetStore)
    old = s.pool
    new = TextPool()
    for i in eachindex(s.rows)
        rd = s.rows[i]
        runs = rd.runs
        changed = false
        @inbounds for j in eachindex(runs)
            r = runs[j]
            d = r.data
            (d.text == NO_TEXT && d.formula == NO_TEXT) && continue
            t = _move_text(new, old, d.text)
            f = _move_text(new, old, d.formula)
            (t == d.text && f == d.formula) && continue
            # a changed row gets new runs: a row held from before (`eachrow`) keeps its runs with the old pool
            changed || (runs=copy(runs); changed=true)
            runs[j] = CellRun(
                r.col,
                r.count,
                CellData(d.kind, d.flags, d.style, d.bits, t, f, d.colspan, d.rowspan),
            )
        end
        changed && (s.rows[i] = RowData(rd.row, rd.count, runs))
    end
    new.base = length(new)
    s.pool = new
    return s
end

# Compacts the pool once it has grown to twice its size when last read or compacted (and by
# 4096 texts): edits that replace text leave the old text behind until then. Run at the end of
# the operations that rewrite many formulas, never inside one, since it renumbers the texts.
function _maybe_compact!(s::SheetStore)
    return length(s.pool) > 2 * s.pool.base + 4096 ? _compact_pool!(s) : s
end

# The area of the array formula holding cell (row, col), in `arrays` (sorted by anchor), or `nothing`.
function _array_at(arrays::Vector{ArrayArea}, row::Integer, col::Integer)
    for a in arrays
        row_number(a.start) > row && break
        row <= row_number(a.stop) &&
            column_number(a.start) <= col <= column_number(a.stop) &&
            return a
    end
    return nothing
end

# The area of the array formula anchored at (row, col), or `nothing`.
function _array_anchored(arrays::Vector{ArrayArea}, row::Integer, col::Integer)
    for a in arrays
        r = row_number(a.start)
        r > row && break
        r == row && column_number(a.start) == col && return a
    end
    return nothing
end

const _NO_ARRAYS = ArrayArea[]

# The row holding row number `row`, or `nothing`.
_row_at(s::SheetStore, row::Integer) = _row_at(s.rows, row)
function _row_at(rows::Vector{RowData}, row::Integer)
    lo, hi = 1, length(rows)
    while lo <= hi
        mid = (lo + hi) >>> 1
        @inbounds rd = rows[mid]
        if row < rd.row
            hi = mid - 1
        elseif row > _lastrow(rd)
            lo = mid + 1
        else
            return rd
        end
    end
    return nothing
end

# The stored data of cell (row, col), or `nothing`.
function cell_data(s::SheetStore, row::Integer, col::Integer)
    rd = _row_at(s, row)
    rd === nothing && return nothing
    run = _run_at(rd.runs, col)
    return run === nothing ? nothing : run.data
end

# The index of the first stored row that ends at or after `row` (length + 1 if none).
_first_row_index(s::SheetStore, row::Integer) = _first_row_index(s.rows, row)
function _first_row_index(rows::Vector{RowData}, row::Integer)
    lo, hi = 1, length(rows)
    while lo <= hi
        mid = (lo + hi) >>> 1
        if _lastrow(@inbounds rows[mid]) < row
            lo = mid + 1
        else
            hi = mid - 1
        end
    end
    return lo
end
