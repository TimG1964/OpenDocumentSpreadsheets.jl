# Tables from worksheets: `eachtablerow`, `gettable`, `readtable`, `readto`. The table logic
# is SheetCore's (src/core/tablerows.jl); this file gives it a worksheet's rows.
#
# Signatures and keywords follow XLSX.jl 0.13.4 (src/table.jl `eachtablerow`, `gettable`;
# src/read.jl `readtable`, `readto`), MIT License, Copyright (c) 2018-2026 Felipe Noronha
# Tavares and other contributors. `table_name` reads a table: LibreOffice's database range.

const TABLE_READ_KEYWORDS_DOC = """
`columns` can also be a cell range, such as `"A6:F21"` (or a `CellRange`): then the table is read from those
rows only. Its first row is the table's first row (its header, if `header=true`), and its
last row is the last row read. Use this to read one of several tables on a sheet.

Use `first_row` to give the first row of the table (its header, if `header=true`). Without
it, the table starts at the first row with data in its first column.

`header` (default `true`) says whether the first row holds the column labels. Without a
header, and without `column_labels`, the labels are the column letters.

`column_labels` gives the labels as a vector of `Symbol`s or strings.

`normalizenames=true` turns the labels into valid Julia identifiers.

`missing_strings` gives strings (one, or a vector) to read as `missing`.

`infer_eltypes` (default `true`) gives each column the narrowest element type of its
values; otherwise columns are `Vector{Any}`.

`stop_in_empty_row` (default `true`) ends the table at the first empty row.
`stop_in_row_function` is a function of a `TableRow` returning `true` at the row that ends
the table (that row is left out).

`keep_empty_rows` (default `false`) keeps rows whose values are all `missing` between the
first and the last row of the table."""

"""
    eachtablerow(sheet, [columns]; [first_row], [column_labels], [header],
                 [stop_in_empty_row], [stop_in_row_function], [keep_empty_rows],
                 [normalizenames], [missing_strings]) -> TableRowIterator

An iterator of the rows of the table in `sheet`, each a `TableRow` (index it with a column
number or label: `r[1]`, `r[:name]`). `columns` is a column range such as `"B:E"`, or a cell
range such as `"B6:E21"`; without it, the columns are the first run of consecutive non-empty cells in the table's first row.

$TABLE_READ_KEYWORDS_DOC
"""
function eachtablerow(
    ws::Worksheet, cols::Union{ColumnRange,CellRange,AbstractString}; kw...
)
    return SheetCore.eachtablerow(_table_rows(ws, cols), cols; sheetname=ws.name, kw...)
end
function eachtablerow(ws::Worksheet; kw...)
    return SheetCore.eachtablerow(eachrow(ws); sheetname=ws.name, kw...)
end

# The rows a table in the columns `cols` is read from: with the cache off, only those columns' cells.
# SheetCore's table reader looks at nothing else in a row but its number and whether it is empty.
function _table_rows(ws::Worksheet, cols::Union{ColumnRange,CellRange,AbstractString})
    is_cache_enabled(ws) && return eachrow(ws)
    if cols isa AbstractString
        cols = SheetCore.is_valid_cellrange(cols) ? CellRange(cols) : ColumnRange(cols)
    end
    cols isa CellRange && return SheetRowStreamIterator(
        ws, column_number(cols.start):column_number(cols.stop)
    )
    return SheetRowStreamIterator(ws, cols.start:cols.stop)
end

"""
    gettable(sheet, [columns]; [first_row], [column_labels], [header], [infer_eltypes],
             [stop_in_empty_row], [stop_in_row_function], [keep_empty_rows],
             [normalizenames], [missing_strings]) -> DataTable

The table in `sheet` as a `DataTable`, which any Tables.jl sink accepts
(`DataFrame(gettable(sheet))`). `columns` selects the columns (`"B:D"`); without it, the
table's columns are found as in [`eachtablerow`](@ref).

$TABLE_READ_KEYWORDS_DOC
"""
function gettable(
    ws::Worksheet,
    cols::Union{ColumnRange,CellRange,AbstractString};
    infer_eltypes::Bool=true,
    kw...,
)
    return SheetCore.gettable(eachtablerow(ws, cols; kw...); infer_eltypes)
end
function gettable(ws::Worksheet; infer_eltypes::Bool=true, kw...)
    return SheetCore.gettable(eachtablerow(ws; kw...); infer_eltypes)
end

"""
    readtable(source, [sheet, [columns]]; [table_name], [first_row], [column_labels], [header],
              [infer_eltypes], [stop_in_empty_row], [stop_in_row_function],
              [keep_empty_rows], [normalizenames], [missing_strings]) -> DataTable

Read a table, a block of rows under a header row, from a file path or `IO`: the table on `sheet` (a
name or number; the first sheet if not given), as [`gettable`](@ref) reads it. The sheet is read
row by row and not kept in memory.

The first row gives the column labels, and each column gets the element type of its values. To get
the cells as they are instead, a header row included, use [`readdata`](@ref).

```julia
using DataFrames
df = DataFrame(readtable("budget.ods", "Income"))
readtable("budget.ods", "Income", "A:B")          # only columns A and B
readtable("budget.ods", "Income", "A1:C7")        # the header in row 1, then Jan to Jun only
```

$TABLE_READ_KEYWORDS_DOC

`table_name` reads a database range (see [`table`](@ref)) instead: its data rows, without its
header and totals rows, as [`gettable`](@ref) reads a [`Table`](@ref), from `sheet` or, if none is
given, from the whole file. The range's cells are its own, so `columns`, `first_row`, `header`,
`column_labels`, `stop_in_empty_row`, `stop_in_row_function` and `keep_empty_rows` don't apply
(`columns` with `table_name` is an error).

An `enable_cache` keyword is accepted, and has no effect.
"""
function readtable(
    source::Union{AbstractString,IO},
    sheet::Union{AbstractString,Integer},
    cols::Union{ColumnRange,CellRange,AbstractString};
    enable_cache::Bool=false,
    table_name::Union{Nothing,AbstractString}=nothing,
    kw...,
)
    table_name === nothing || throw(
        ODSError("Give `columns` or `table_name`, not both: a table's range is its own."),
    )
    xf = _open_through(source, sheet)
    return gettable(getsheet(xf, sheet), cols; kw...)
end
function readtable(
    source::Union{AbstractString,IO},
    sheet::Union{AbstractString,Integer};
    enable_cache::Bool=false,
    table_name::Union{Nothing,AbstractString}=nothing,
    kw...,
)
    table_name === nothing || return _read_named_table(source, sheet, table_name; kw...)
    xf = _open_through(source, sheet)
    return gettable(getsheet(xf, sheet); kw...)
end
function readtable(
    source::Union{AbstractString,IO};
    table_name::Union{Nothing,AbstractString}=nothing,
    kw...,
)
    table_name === nothing || return _read_named_table(source, nothing, table_name; kw...)
    return readtable(source, 1; kw...)
end

# A table's data rows from a file: the whole content is read, as the tables follow the sheets.
function _read_named_table(
    source,
    sheet,
    name::AbstractString;
    infer_eltypes::Bool=true,
    normalizenames::Bool=false,
    missing_strings=nothing,
    kw...,
)
    source isa AbstractString &&
        !isfile(source) &&
        throw(ODSError("File $source not found."))
    xf = _open_bytes(read(source), source isa AbstractString ? String(source) : "IO", false)
    t = sheet === nothing ? table(xf, name) : table(getsheet(xf, sheet), name)
    return gettable(t; infer_eltypes, normalizenames, missing_strings)
end

"""
    readto(source, [sheet, [columns]], sink; kw...)

Read a table with [`readtable`](@ref) and pass it to the Tables.jl `sink`, such as
`DataFrame`: `readto("budget.ods", "Income", DataFrame)`.
"""
function readto(source::Union{AbstractString,IO}, sink; kw...)
    return sink(Tables.CopiedColumns(readtable(source; kw...)))
end
function readto(
    source::Union{AbstractString,IO}, sheet::Union{AbstractString,Integer}, sink; kw...
)
    return sink(Tables.CopiedColumns(readtable(source, sheet; kw...)))
end
function readto(
    source::Union{AbstractString,IO},
    sheet::Union{AbstractString,Integer},
    cols::Union{ColumnRange,CellRange,AbstractString},
    sink;
    kw...,
)
    return sink(Tables.CopiedColumns(readtable(source, sheet, cols; kw...)))
end

#
# Transposed tables: XLSX.jl's `gettransposedtable` and `readtransposedtable`
#

const TRANSPOSED_KEYWORDS_DOC = """
Empty rows and columns around the table are left out.

`first_column` is the table's first column, a letter (`"E"`) or a number (`5`): without it, the
first with data.

`header` (default `true`) says whether the first column holds the labels. Without a header, and
without `column_labels`, the labels are `Col_1`, `Col_2` and so on.

`column_labels` gives the labels as a vector of `Symbol`s or strings.

`normalizenames=true` turns the labels into valid Julia identifiers."""

"""
    gettransposedtable(sheet, [rows]; [first_column], [column_labels], [header],
                       [normalizenames]) -> DataTable

The table in `sheet` whose variables are in rows instead of columns, as a `DataTable` with a column
for each row:

```
Category    A   B   C   D
variable 1  10  20  30  40
variable 2  15  25  35  40
```

`rows` gives the table's rows, such as `"2:7"`: without it, they are all the rows in use.

$TRANSPOSED_KEYWORDS_DOC

See also [`readtransposedtable`](@ref), [`gettable`](@ref).
"""
function gettransposedtable(
    ws::Worksheet,
    rows::Union{Nothing,AbstractString}=nothing;
    first_column=nothing,
    column_labels=nothing,
    header::Bool=true,
    normalizenames::Bool=false,
)
    dim = get_dimension(ws)
    top, bottom = row_number(dim.start), row_number(dim.stop)
    left, right = column_number(dim.start), column_number(dim.stop)
    if rows !== nothing
        rng = RowRange(rows)
        (rng.start < top || rng.stop > bottom) &&
            throw(ODSError("Rows $rows go outside the sheet's cells in use, $dim."))
        top, bottom = rng.start, rng.stop
    end
    if first_column !== nothing
        c = if first_column isa AbstractString
            SheetCore.decode_column_number(first_column)
        else
            first_column
        end
        c isa Integer || throw(
            ODSError(
                "`first_column` is a column's letters or number, such as `E` or 5, not $(repr(first_column)).",
            ),
        )
        left <= c <= right || throw(
            ODSError("Column $first_column is outside the sheet's cells in use, $dim.")
        )
        left = Int(c)
    end
    m = Matrix{Any}(getdata(ws, CellRange(top, left, bottom, right)))
    r = findall(row -> !all(ismissing, row), eachrow(m))
    c = findall(col -> !all(ismissing, col), eachcol(m))
    isempty(r) && throw(ODSError("The rows hold no data."))
    m = m[first(r):last(r), first(c):last(c)]
    labels = if column_labels !== nothing
        column_labels
    elseif header
        m[:, 1]
    else
        ["Col_$i" for i in axes(m, 1)]
    end
    length(labels) == size(m, 1) || throw(
        ODSError(
            "There are $(length(labels)) column labels for $(size(m, 1)) rows of data."
        ),
    )
    data = Any[SheetCore.typed_column(m[i, (header ? 2 : 1):end]) for i in axes(m, 1)]
    return DataTable(
        data, normalizenames ? SheetCore.normalizename.(string.(labels)) : Symbol.(labels)
    )
end

"""
    readtransposedtable(source, [sheet, [rows]]; [first_column], [column_labels], [header],
                        [normalizenames]) -> DataTable

Read a table whose variables are in rows instead of columns from a file path or `IO`: the table on
`sheet` (a name or number; the first sheet if not given), as [`gettransposedtable`](@ref) reads it.

```julia
using DataFrames
ods = newods("Summary")
ods["Summary"]["B2:D3"] = ["Rent" 500 510; "Food" 210 190]
writeods("summary.ods", ods)
df = DataFrame(readtransposedtable("summary.ods", "Summary", "2:3"; first_column = "B"))
```

$TRANSPOSED_KEYWORDS_DOC
"""
function readtransposedtable(
    source::Union{AbstractString,IO},
    sheet::Union{AbstractString,Integer}=1,
    rows::Union{Nothing,AbstractString}=nothing;
    kw...,
)
    return gettransposedtable(getsheet(_open_through(source, sheet), sheet), rows; kw...)
end
