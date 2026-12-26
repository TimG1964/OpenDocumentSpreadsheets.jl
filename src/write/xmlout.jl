# Writing cells, rows and tables as ODF XML, from the store.
#
# A cell is written as LibreOffice writes one: its style, repeat and
# spans, its formula, its value attributes by type, and its text as `text:p` paragraphs
# (runs of spaces as `text:s`, tabs as `text:tab`, one paragraph per line). Numbers are
# written in their shortest exact form; a formula is written without a result,
# which LibreOffice computes on load.

# A text as paragraphs: lines become text:p; a run of n > 1 spaces, or a space at
# the start or end of a paragraph, becomes text:s; tabs become text:tab.
function _write_paragraphs(io::IO, s::AbstractString)
    # most texts need no text:s, text:tab or second paragraph: write them at once
    if _plain_text(s)
        print(io, "<text:p>")
        _escape_text(io, s)
        print(io, "</text:p>")
        return nothing
    end
    for line in eachsplit(replace(s, "\r\n" => "\n", '\r' => '\n'), '\n')
        if isempty(line)
            print(io, "<text:p/>")
            continue
        end
        print(io, "<text:p>")
        _write_line(io, line, true, true)
        print(io, "</text:p>")
    end
    return nothing
end

# Text within a paragraph, as ODF keeps it: a run of several spaces, or one space at the start
# (`atstart`: the text starts its paragraph) or end (`atend`) of the paragraph, as text:s; a tab
# as text:tab; the rest escaped.
function _write_line(io::IO, line::AbstractString, atstart::Bool, atend::Bool)
    chars = collect(line)
    i = 1
    n = length(chars)
    while i <= n
        c = chars[i]
        if c == ' '
            j = i
            while j < n && chars[j + 1] == ' '
                j += 1
            end
            run = j - i + 1
            if run == 1 && !(atstart && i == 1) && !(atend && j == n)
                print(io, ' ')
            else
                if run == 1
                    print(io, "<text:s/>")
                else
                    print(io, "<text:s text:c=\"", run, "\"/>")
                end
            end
            i = j + 1
        elseif c == '\t'
            print(io, "<text:tab/>")
            i += 1
        else
            if c == '&'
                print(io, "&amp;")
            elseif c == '<'
                print(io, "&lt;")
            elseif c == '>'
                print(io, "&gt;")
            else
                print(io, c)
            end
            i += 1
        end
    end
    return nothing
end

# A text that is one paragraph with no tab, no run of spaces and no space at either end.
function _plain_text(s::AbstractString)
    isempty(s) && return false
    prev = ' '                                   # a space at the start is not plain
    for c in s
        (c == '\n' || c == '\r' || c == '\t') && return false
        c == ' ' && prev == ' ' && return false
        prev = c
    end
    return prev != ' '
end

# `<table:table-cell [table:style-name="…"] office:value-type="…" office:(date-)value="`,
# by style, value type and whether a Default style is written, built once per style index
# (a document is written by one task at a time).
function _cell_prefix(styles::StyleIndex, style::Int32, kind::CellKind, style_default::Bool)
    key = (style, UInt8(kind), style_default)
    p = get(styles.prefixes, key, nothing)
    p === nothing || return p
    io = IOBuffer()
    print(io, "<table:table-cell")
    if style != 0
        print(io, " table:style-name=\"")
        _escape_attr(io, style_name(styles, style))
        print(io, '"')
    elseif style_default
        print(io, " table:style-name=\"Default\"")
    end
    print(
        io,
        " office:value-type=\"",
        _value_type(kind),
        "\" ",
        kind === CK_DATE ? "office:date-value" : "office:value",
        "=\"",
    )
    p = String(take!(io))
    styles.prefixes[key] = p
    return p
end

# Numbers, dates, times and durations as text, through the document's digit buffer
# (`StyleIndex.numbuf`; a document is written by one task at a time) and SheetCore's
# `write_integer` / `write_float` (adapted from XLSX.jl), so that no string is made for
# each value.

_two(io, buf, x) = SheetCore.write_integer(io, buf, x; mindigits=2)

function _write_date(io::IO, buf::Vector{UInt8}, d::Dates.Date)
    y, m, dd = Dates.yearmonthday(d)
    y < 0 && write(io, UInt8('-'))
    SheetCore.write_integer(io, buf, abs(y); mindigits=4)
    write(io, UInt8('-'))
    _two(io, buf, m)
    write(io, UInt8('-'))
    return _two(io, buf, dd)
end

function _write_datetime(io::IO, buf::Vector{UInt8}, t::Dates.DateTime)
    _write_date(io, buf, Dates.Date(t))
    write(io, UInt8('T'))
    _two(io, buf, Dates.hour(t))
    write(io, UInt8(':'))
    _two(io, buf, Dates.minute(t))
    write(io, UInt8(':'))
    _two(io, buf, Dates.second(t))
    ms = Dates.millisecond(t)
    return ms == 0 ||
           (write(io, UInt8('.')); SheetCore.write_integer(io, buf, ms; mindigits=3))
end

# An ISO 8601 duration in LibreOffice's form: [-]PT{h}H{mm}M{ss[.fffffffff]}S.
function _write_duration(io::IO, buf::Vector{UInt8}, ns::Int64)
    ns < 0 && write(io, UInt8('-'))
    a = unsigned(abs(Int128(ns)))
    secs, frac = divrem(a, UInt128(1_000_000_000))
    h, rest = divrem(secs, UInt128(3600))
    m, s = divrem(rest, UInt128(60))
    write(io, "PT")
    _two(io, buf, h)
    write(io, UInt8('H'))
    _two(io, buf, m)
    write(io, UInt8('M'))
    _two(io, buf, s)
    if frac != 0
        f = rstrip(lpad(string(frac), 9, '0'), '0')
        print(io, '.', f)
    end
    return write(io, UInt8('S'))
end

# The text of a number as written.
function _write_number(io::IO, buf::Vector{UInt8}, d::CellData, pool::TextPool)
    if (d.flags & F_INTLIKE) != 0
        if d.text != NO_TEXT && d.kind === CK_FLOAT
            write(io, pooltext(pool, d.text)::String)
        else
            SheetCore.write_integer(io, buf, Int64(reinterpret(Float64, d.bits)))
        end
    else
        SheetCore.write_float(io, buf, reinterpret(Float64, d.bits))
    end
    return nothing
end

_value_type(k::CellKind) =
    if k === CK_FLOAT
        "float"
    elseif k === CK_PERCENT
        "percentage"
    elseif k === CK_CURRENCY
        "currency"
    elseif (k === CK_DATE || k === CK_DATETIME)
        "date"
    elseif k === CK_TIME
        "time"
    elseif k === CK_BOOL
        "boolean"
    else
        "string"
    end

# The value attribute of a typed (non-text) cell, for a cell written without display text.
function _write_value_attr(io::IO, buf::Vector{UInt8}, d::CellData, pool::TextPool)
    k = d.kind
    if k === CK_FLOAT || k === CK_PERCENT || k === CK_CURRENCY
        k === CK_CURRENCY &&
            d.text != NO_TEXT &&
            (
                print(io, " office:currency=\"");
                _escape_attr(io, pooltext(pool, d.text)::String);
                print(io, '"')
            )
        print(io, " office:value=\"")
        _write_number(io, buf, d, pool)
        print(io, '"')
    elseif k === CK_DATE
        print(io, " office:date-value=\"")
        _write_date(io, buf, _date_from_days(reinterpret(Int64, d.bits)))
        print(io, '"')
    elseif k === CK_DATETIME
        print(io, " office:date-value=\"")
        _write_datetime(io, buf, _datetime_from_ms(reinterpret(Int64, d.bits)))
        print(io, '"')
    elseif k === CK_TIME
        print(io, " office:time-value=\"")
        _write_duration(io, buf, reinterpret(Int64, d.bits))
        print(io, '"')
    elseif k === CK_BOOL
        print(io, " office:boolean-value=\"", d.bits != 0 ? "true" : "false", '"')
    end
    return nothing
end

"""
    write_cell(io, d::Union{CellData,Nothing}, styles; repeat=1, style_default=false, display=true, matrix=nothing)

Write one `table:table-cell` (or `table:covered-table-cell`). `nothing` is an empty cell.
With `style_default`, a cell in the `Default` style says so (`table:style-name="Default"`),
because its row or column has a default style it must not take. With `display=false`, a
number, date, time or boolean cell is written without its display text (`text:p`), which
readers recompute from the value. `matrix` is the area of the array formula that `d` anchors.
"""
function write_cell(io::IO, ::Nothing, styles::StyleIndex; kw...)
    return write_cell(io, nothing, styles, _NO_POOL; kw...)
end
function write_cell(
    io::IO,
    d::Union{Nothing,CellData},
    styles::StyleIndex,
    pool::TextPool;
    repeat::Integer=1,
    style_default::Bool=false,
    display::Bool=true,
    matrix::Union{Nothing,ArrayArea}=nothing,
)
    if d === nothing
        print(io, "<table:table-cell")
        style_default && print(io, " table:style-name=\"Default\"")
        repeat > 1 && print(io, " table:number-columns-repeated=\"", repeat, "\"")
        print(io, "/>")
        return nothing
    end
    buf = styles.numbuf
    covered = (d.flags & F_COVERED) != 0
    # the common cell: a plain number or date, written from a cached prefix
    if repeat == 1 &&
        !covered &&
        d.colspan == 1 &&
        d.rowspan == 1 &&
        d.formula == NO_TEXT &&
        (d.kind === CK_FLOAT || d.kind === CK_DATE) &&
        display
        write(io, _cell_prefix(styles, d.style, d.kind, style_default))
        if d.kind === CK_FLOAT
            _write_number(io, buf, d, pool)
            write(io, "\"><text:p>")
            _write_number(io, buf, d, pool)
        else
            x = _date_from_days(reinterpret(Int64, d.bits))
            _write_date(io, buf, x)
            write(io, "\"><text:p>")
            _write_date(io, buf, x)
        end
        write(io, "</text:p></table:table-cell>")
        return nothing
    end
    print(io, covered ? "<table:covered-table-cell" : "<table:table-cell")
    if d.style > 0
        print(io, " table:style-name=\"")
        _escape_attr(io, style_name(styles, d.style))
        print(io, '"')
    elseif d.style == 0 && style_default         # (-1: a formatted empty cell with no style of its own)
        print(io, " table:style-name=\"Default\"")
    end
    repeat > 1 && print(io, " table:number-columns-repeated=\"", repeat, "\"")
    d.colspan > 1 && print(io, " table:number-columns-spanned=\"", d.colspan, "\"")
    d.rowspan > 1 && print(io, " table:number-rows-spanned=\"", d.rowspan, "\"")
    if matrix !== nothing                          # an array formula's area, as LibreOffice writes it
        print(
            io,
            " table:number-matrix-columns-spanned=\"",
            column_number(matrix.stop) - column_number(matrix.start) + 1,
            "\" table:number-matrix-rows-spanned=\"",
            row_number(matrix.stop) - row_number(matrix.start) + 1,
            '"',
        )
        matrix.spill && print(io, " loext:spill=\"true\"")
    end
    if d.formula != NO_TEXT
        print(io, " table:formula=\"")
        _escape_attr(io, pooltext(pool, d.formula)::String)
        print(io, '"')
    end
    k = d.kind
    if k === CK_EMPTY || k === CK_ERROR
        print(io, "/>")
        return nothing
    end
    print(io, " office:value-type=\"", _value_type(k), '"')
    if !display && k !== CK_STRING
        _write_value_attr(io, buf, d, pool)
        print(io, "/>")
        return nothing
    end
    if k === CK_FLOAT || k === CK_PERCENT || k === CK_CURRENCY
        k === CK_CURRENCY &&
            d.text != NO_TEXT &&
            (
                print(io, " office:currency=\"");
                _escape_attr(io, pooltext(pool, d.text)::String);
                print(io, '"')
            )
        print(io, " office:value=\"")
        _write_number(io, buf, d, pool)
        print(io, "\"><text:p>")
        _write_number(io, buf, d, pool)
        print(io, "</text:p>")
    elseif k === CK_DATE
        x = _date_from_days(reinterpret(Int64, d.bits))
        print(io, " office:date-value=\"")
        _write_date(io, buf, x)
        print(io, "\"><text:p>")
        _write_date(io, buf, x)
        print(io, "</text:p>")
    elseif k === CK_DATETIME
        x = _datetime_from_ms(reinterpret(Int64, d.bits))
        print(io, " office:date-value=\"")
        _write_datetime(io, buf, x)
        print(io, "\"><text:p>")
        _write_date(io, buf, Dates.Date(x))
        print(io, ' ')
        _two(io, buf, Dates.hour(x))
        print(io, ':')
        _two(io, buf, Dates.minute(x))
        print(io, ':')
        _two(io, buf, Dates.second(x))
        print(io, "</text:p>")
    elseif k === CK_TIME
        ns = reinterpret(Int64, d.bits)
        print(io, " office:time-value=\"")
        _write_duration(io, buf, ns)
        print(io, "\"><text:p>")
        ns < 0 && print(io, '-')
        secs = div(abs(Int128(ns)), 1_000_000_000)
        _two(io, buf, div(secs, 3600))
        print(io, ':')
        _two(io, buf, div(rem(secs, 3600), 60))
        print(io, ':')
        _two(io, buf, rem(secs, 60))
        print(io, "</text:p>")
    elseif k === CK_BOOL
        b = d.bits != 0
        print(
            io,
            " office:boolean-value=\"",
            b ? "true" : "false",
            "\"><text:p>",
            b ? "TRUE" : "FALSE",
            "</text:p>",
        )
    else # CK_STRING
        print(io, '>')
        if (d.flags & F_RICH) != 0
            print(io, styles.rich[d.bits])          # a hyperlink's paragraphs
        else
            _write_paragraphs(io, something(pooltext(pool, d.text), ""))
        end
    end
    print(io, covered ? "</table:covered-table-cell>" : "</table:table-cell>")
    return nothing
end

# The cells of a stored row (row number `row`), with empty cells between runs; `arrays`: the sheet's
# array formulas' areas.
function write_row_cells(
    io::IO,
    runs::Vector{CellRun},
    styles::StyleIndex,
    pool::TextPool;
    from::Int=1,
    style_default=(c -> false),
    display::Bool=true,
    row::Int=0,
    arrays::Vector{ArrayArea}=_NO_ARRAYS,
)
    col = from
    for run in runs
        run.col < col && continue
        run.col > col && write_cell(io, nothing, styles; repeat=Int(run.col) - col)
        _write_run_cells(
            io,
            run.data,
            styles,
            pool,
            Int(run.col),
            Int(run.count),
            style_default(Int(run.col)),
            display,
            row,
            arrays,
        )
        col = _lastcol(run) + 1
    end
    return col
end

# `n` cells like `d` from column `c` of row `row`. The first is an array formula's anchor when
# `arrays` says so; the rest of a repeated anchor are plain cells.
function _write_run_cells(
    io::IO,
    d::CellData,
    styles::StyleIndex,
    pool::TextPool,
    c::Int,
    n::Int,
    sd::Bool,
    display::Bool,
    row::Int,
    arrays::Vector{ArrayArea},
)
    m = d.formula == NO_TEXT || isempty(arrays) ? nothing : _array_anchored(arrays, row, c)
    if m === nothing
        write_cell(io, d, styles, pool; repeat=n, style_default=sd, display)
    else
        write_cell(io, d, styles, pool; style_default=sd, display, matrix=m)
        n > 1 && write_cell(io, d, styles, pool; repeat=n - 1, style_default=sd, display)
    end
    return nothing
end

const _EMPTY_ROW = "<table:table-row><table:table-cell/></table:table-row>"

function _write_empty_rows(io::IO, n::Integer)
    n <= 0 && return nothing
    if n == 1
        print(io, _EMPTY_ROW)
    else
        print(
            io,
            "<table:table-row table:number-rows-repeated=\"",
            n,
            "\"><table:table-cell/></table:table-row>",
        )
    end
    return nothing
end

"""
    write_rows(io, rows, styles, pool, from)

Write stored rows (with empty rows before and between them) from row `from`; returns the
row after the last one written.
"""
function write_rows(
    io::IO,
    rows,
    styles::StyleIndex,
    pool::TextPool,
    from::Int;
    display::Bool=true,
    arrays::Vector{ArrayArea}=_NO_ARRAYS,
)
    next = from
    for rd in rows
        rd.row < next && continue
        _write_empty_rows(io, Int(rd.row) - next)
        # repeated rows holding a merge's anchor are written one by one (a repeated row's
        # merge is its first row's only)
        alone = rd.count > 1 && _has_anchor(rd)
        for r in (alone ? (Int(rd.row):_lastrow(rd)) : (Int(rd.row):Int(rd.row)))
            print(io, "<table:table-row")
            !alone &&
                rd.count > 1 &&
                print(io, " table:number-rows-repeated=\"", rd.count, "\"")
            print(io, '>')
            write_row_cells(io, rd.runs, styles, pool; display, row=r, arrays)
            print(io, "</table:table-row>")
        end
        next = _lastrow(rd) + 1
    end
    return next
end

#
# Rows with formats: the store's cells, the formatted empty cells, and the row and
# column attributes
#

# Writes columns x:y of a row from its stored cells `vals` and formatted empty cells `emps`
# (disjoint, in column order). Columns with neither are written by `gap(n)`. A cell in the
# Default style says so where its row (`rowdefault`) or column (`coldefault(a, b)`) has a
# default style.
function write_merged_cells(
    io::IO,
    styles::StyleIndex,
    pool::TextPool,
    vals::Vector{CellRun},
    emps::Vector{CellRun},
    x::Int,
    y::Int,
    rowdefault::Bool,
    coldefault,
    gap;
    display::Bool=true,
    row::Int=0,
    arrays::Vector{ArrayArea}=_NO_ARRAYS,
)
    i = 1
    j = 1
    while i <= length(vals) && _lastcol(vals[i]) < x
        i += 1
    end
    while j <= length(emps) && _lastcol(emps[j]) < x
        j += 1
    end
    pos = x
    while true
        vi = i <= length(vals) && vals[i].col <= y
        ej = j <= length(emps) && emps[j].col <= y
        (vi || ej) || break
        usev = vi && (!ej || vals[i].col < emps[j].col)
        run = usev ? vals[i] : emps[j]
        usev ? (i += 1) : (j += 1)
        lo = max(Int(run.col), x)
        hi = min(_lastcol(run), y)
        lo > pos && gap(lo - pos)
        _write_run_cells(
            io,
            run.data,
            styles,
            pool,
            lo,
            hi - lo + 1,
            rowdefault || coldefault(lo, hi),
            display,
            row,
            arrays,
        )
        pos = hi + 1
    end
    pos <= y && gap(y - pos + 1)
    return nothing
end

_lastcol(runs::Vector{CellRun}) = isempty(runs) ? 0 : _lastcol(runs[end])

# Whether a column in a:b has a default cell style.
function _any_col_default(cols::Vector{ColFormat}, a::Int, b::Int)
    i = _fmt_index(cols, a)
    while i <= length(cols) && _start(cols[i]) <= b
        cols[i].default >= 0 && return true
        i += 1
    end
    return false
end

# The attributes of a column or row element for a format run (style, default, visibility).
function _write_line_attrs(io::IO, r::Union{ColFormat,RowFormat}, styles::StyleIndex)
    isempty(r.style) ||
        (print(io, " table:style-name=\""); _escape_attr(io, r.style); print(io, '"'))
    r.visibility == _VISIBLE ||
        (print(io, " table:visibility=\""); _escape_attr(io, r.visibility); print(io, '"'))
    return r.default >= 0 && (
        print(io, " table:default-cell-style-name=\"");
        _escape_attr(io, style_name(styles, r.default));
        print(io, '"')
    )
end

# table:table-column elements for columns a:b, by their formats.
function write_columns(io::IO, cols::Vector{ColFormat}, styles::StyleIndex, a::Int, b::Int)
    c = a
    i = _fmt_index(cols, a)
    while c <= b
        r = i <= length(cols) && _start(cols[i]) <= b ? cols[i] : nothing
        if r === nothing || _start(r) > c                  # columns without a format
            n = (r === nothing ? b : _start(r) - 1) - c + 1
            print(io, "<table:table-column")
            n > 1 && print(io, " table:number-columns-repeated=\"", n, "\"")
            print(io, "/>")
            c += n
            continue
        end
        n = min(_stop(r), b) - c + 1
        print(io, "<table:table-column")
        _write_line_attrs(io, r, styles)
        n > 1 && print(io, " table:number-columns-repeated=\"", n, "\"")
        print(io, "/>")
        c += n
        i += 1
    end
    return nothing
end

"""
    write_model_rows(io, store, f::SheetFormats, styles, from; upto = MAX_ROWS, pad = false) -> Int

Write the rows from row `from` on (to row `upto`), with their cells, formatted empty cells and
row formats (and empty rows between them). With `pad`, empty rows fill the rest of the span to
`upto`. Returns the row after the last one written.
"""
function write_model_rows(
    io::IO,
    s::SheetStore,
    f::SheetFormats,
    styles::StyleIndex,
    from::Int;
    display::Bool=true,
    upto::Int=SheetCore.MAX_ROWS,
    pad::Bool=false,
    ws=nothing,
)
    bps = Int[]
    last = upto
    _row_bounds!(bps, s.rows, from, last)
    _row_bounds!(bps, f.cells, from, last)
    _row_bounds!(bps, f.rows, from, last)
    _anchor_bounds!(bps, s.rows, from, last)      # each row of repeated merge anchors alone
    _anchor_bounds!(bps, f.cells, from, last)
    if ws !== nothing
        _edit_bounds!(bps, ws, from, last)        # a row with notes or frames is written alone
        _val_bounds!(bps, ws, from, last)         # validation blocks start and end segments
    end
    if isempty(bps)
        pad || return from
        _write_empty_rows(io, upto - from + 1)
        return upto + 1
    end
    pts = _segment_points(bps, from, min(maximum(bps) - 1, last))
    next = from
    for k in 1:(length(pts) - 1)
        a = pts[k]
        b = pts[k + 1] - 1
        vals = _runs_of(s.rows, a)
        emps = _runs_of(f.cells, a)
        rf = _fmt_at(f.rows, a)
        (
            isempty(vals) &&
            isempty(emps) &&
            (rf === nothing || _isblank(rf)) &&
            (ws === nothing || !_val_row(ws, a))
        ) && continue
        _write_empty_rows(io, a - next)
        print(io, "<table:table-row")
        rf === nothing || _write_line_attrs(io, rf, styles)
        b > a && print(io, " table:number-rows-repeated=\"", b - a + 1, "\"")
        print(io, '>')
        lastc = max(
            _lastcol(vals),
            _lastcol(emps),
            rf === nothing ? 0 : Int(rf.ncells),
            ws === nothing ? 0 : _val_lastcol(ws, a),
        )
        if lastc == 0
            print(io, "<table:table-cell/>")
        else
            rowdefault = rf !== nothing && rf.default >= 0
            nc = _cell_edits_in(ws, a, 1, lastc)
            vs = ws === nothing ? _NO_VAL_SEGS : _val_layer_in(ws, a, 1, lastc)
            if isempty(nc) && isempty(vs)
                write_merged_cells(
                    io,
                    styles,
                    s.pool,
                    vals,
                    emps,
                    1,
                    lastc,
                    rowdefault,
                    (p, q) -> _any_col_default(f.cols, p, q),
                    n -> write_cell(io, nothing, styles; repeat=n);
                    display,
                    row=a,
                    arrays=s.arrays,
                )
            else
                _write_noted_cells(
                    io,
                    styles,
                    s.pool,
                    vals,
                    emps,
                    1,
                    lastc,
                    rowdefault,
                    (p, q) -> _any_col_default(f.cols, p, q),
                    nc,
                    vs,
                    ws;
                    display,
                    row=a,
                    arrays=s.arrays,
                )
            end
        end
        print(io, "</table:table-row>")
        next = b + 1
    end
    if pad && next <= upto
        _write_empty_rows(io, upto - next + 1)
        next = upto + 1
    end
    return next
end

"""
    write_table(io, ws)

A sheet made by OpenDocumentSpreadsheets, written whole: its columns, its rows from the store (with their
formats, if any), and one empty cell for an empty sheet (as LibreOffice writes one).
"""
function write_table(io::IO, ws::Worksheet; display::Bool=true)
    _has_groups(ws.formats) &&
        return _with_groups(o -> _write_table_flat(o, ws; display), io, ws.formats)
    return _write_table_flat(io, ws; display)
end

function _write_table_flat(io::IO, ws::Worksheet; display::Bool=true)
    s = _cached_store(ws)
    f = ws.formats
    styles = get_odsfile(ws).styles
    print(io, "<table:table table:name=\"")
    _escape_attr(io, ws.name)
    print(io, '"')
    p = ws.props                                   # a derived table style
    (p === nothing || p.style === nothing) ||
        (print(io, " table:style-name=\""); _escape_attr(io, p.style); print(io, '"'))
    pa = ws.print                                  # its print area
    (pa === nothing || pa.area === nothing) ||
        (print(io, " table:print-ranges=\""); _escape_attr(io, pa.area); print(io, '"'))
    pr = ws.protection                             # its protection
    if pr !== nothing
        for k in _PROT_ATTRS
            haskey(pr.attrs, k) &&
                (print(io, ' ', k, "=\""); _escape_attr(io, pr.attrs[k]); print(io, '"'))
        end
    end
    print(io, '>')
    pr === nothing || print(io, _protection_xml(pr))
    _page_charts_xml(io, ws)                      # a chart sheet's chart
    dim = store_dimension(s)
    ncols = dim === nothing ? 1 : column_number(dim.stop)
    if f === nothing
        print(io, "<table:table-column")
        ncols > 1 && print(io, " table:number-columns-repeated=\"", ncols, "\"")
        print(io, "/>")
        if isempty(s.rows)
            print(io, _EMPTY_ROW)
        else
            write_rows(io, s.rows, styles, s.pool, 1; display, arrays=s.arrays)
        end
    else
        for rd in f.cells
            ncols = max(ncols, _lastcol(rd.runs))
        end
        isempty(f.cols) || (ncols = max(ncols, _stop(f.cols[end])))
        if ws.valrects !== nothing                 # columns validations reach
            for (rr, cc, v) in ws.valrects
                (v === nothing || isempty(rr) || isempty(cc)) ||
                    (ncols = max(ncols, last(cc)))
            end
        end
        write_columns(io, f.cols, styles, 1, ncols)
        write_model_rows(io, s, f, styles, 1; display, ws) == 1 && print(io, _EMPTY_ROW)
    end
    ln = ws.localnames                             # its names
    (ln === nothing || isempty(ln)) ||
        print(io, "<table:named-expressions>", _names_xml(ln), "</table:named-expressions>")
    ws.cfs === nothing || print(io, _cf_element(ws.cfs))   # its conditional formats
    ws.sparks === nothing || print(io, _spark_element(ws.sparks))   # its sparklines, last
    return print(io, "</table:table>")
end
