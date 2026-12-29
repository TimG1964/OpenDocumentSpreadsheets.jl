# Editing: `newods`, `addsheet!`, `setdata!` / `setindex!`, `setFormula`.
#
# The forms of `setdata!` and indexed assignment follow XLSX.jl 0.13.4 (src/setdata.jl;
# `newxlsx` in src/read.jl; `addsheet!` in src/sheetops.jl), MIT License, Copyright (c)
# 2018-2026 Felipe Noronha Tavares and other contributors. Values go into the run-length
# store (`store_set!`), and edits to sheets read from a file are recorded so that saving
# can patch the file.

function _require_writable(xf::ODSFile, what::AbstractString)
    xf.writable || throw(
        ODSError(
            "Can't $what: the file is read-only. Open it with `openods(…; mode=\"rw\")`, or start one with `newods()`.",
        ),
    )
    _require_whole(xf, what)
    return nothing
end
function _require_writable(ws::Worksheet, what::AbstractString)
    _require_writable(get_odsfile(ws), what)
    ws.touched = true            # its patched save writes it again
    return nothing
end

# A file whose model a structural edit left half-changed is not edited or saved (`_all_or_nothing`).
function _require_whole(xf::ODSFile, what::AbstractString)
    return xf.broken === nothing || throw(
        ODSError(
            "Can't $what: $(xf.broken) failed part-way, so the file's contents in memory are " *
            "only partly changed. The file on disk is as it was: open it again.",
        ),
    )
end

# Runs the changing part of a structural edit (`what`, as "`insertRows`"): one that fails part-way
# leaves the model half-changed, so the file is marked and refuses edits and saves from then on.
# Its checks run before, so a refused call changes nothing. (A snapshot
# of everything an edit touches, to restore, would cost a copy of most of the model.)
function _all_or_nothing(f::Function, xf::ODSFile, what::AbstractString)
    try
        return f()
    catch
        xf.broken = what
        rethrow()
    end
end

"""
    newods(sheetname="") -> ODSFile

A new, empty spreadsheet with one sheet (`Sheet1`, or `sheetname`), open for writing.
Write it with [`writeods`](@ref).

```julia
ods = newods("Results")
sh = ods["Results"]
sh["A1:B1"] = ["Item" "Total"]
sh["A2"] = "Paper"; sh["B2"] = 12.5
writeods("results.ods", ods; overwrite = true)
```
"""
function newods(sheetname::AbstractString="")
    xf = ODSFile(
        "blank.ods",
        nothing,
        "",
        DEFAULT_ODF_VERSION,
        StyleIndex(),
        Worksheet[],
        NameDef[],
        SheetCore.DEFAULT_NULL_DATE,
        true,
        true,
        nothing,
    )
    addsheet!(xf, isempty(sheetname) ? "Sheet1" : sheetname)
    return xf
end

# LibreOffice does not allow these characters in sheet names.
const _BAD_SHEETNAME_CHARS = ('[', ']', '*', '?', ':', '/', '\\')

function _check_sheetname(xf::ODSFile, name::AbstractString)
    isempty(name) && throw(ODSError("A sheet name can't be empty."))
    for c in _BAD_SHEETNAME_CHARS
        occursin(c, name) && throw(
            ODSError(
                "The sheet name `$name` holds `$c`, which LibreOffice does not allow in sheet names.",
            ),
        )
    end
    (startswith(name, '\'') || endswith(name, '\'')) &&
        throw(ODSError("A sheet name can't start or end with an apostrophe: `$name`."))
    _check_xml_text(name)
    hassheet(xf, name) && throw(ODSError("$(xf.source) already has a sheet named `$name`."))
    return nothing
end

"""
    addsheet!(ods::ODSFile, name="") -> Worksheet

Add an empty sheet at the end. Without a name, it is called `SheetN` (the first free N).

```julia
ods = newods("Income")
costs = addsheet!(ods, "Costs")
costs["A1"] = "Month"
sheetnames(ods)           # ["Income", "Costs"]
```
"""
function addsheet!(xf::ODSFile, name::AbstractString="")
    _require_writable(xf, "add a sheet")
    if isempty(name)
        n = length(_sheets(xf)) + 1
        while hassheet(xf, "Sheet$n")
            n += 1
        end
        name = "Sheet$n"
    end
    _check_sheetname(xf, name)
    ws = Worksheet(
        xf,
        String(name),
        length(_sheets(xf)) + 1,
        nothing,
        true,
        SheetStore(),
        nothing,
        ReentrantLock(),
    )
    push!(xf.sheets, ws)
    return ws
end

#
# Setting one cell
#

function _mark_dirty!(ws::Worksheet, row::Int, col::Int)
    ws.entry === nothing && return nothing
    push!(get!(Vector{Int}, ws.dirty, row), col)
    return nothing
end

# Sets one cell to `v`, keeping a merge anchor's spans and, when it fits, the cell's style.
function _set_cell!(ws::Worksheet, row::Int, col::Int, v)
    (1 <= row <= SheetCore.MAX_ROWS && 1 <= col <= SheetCore.MAX_COLS) || throw(
        ODSError(
            "Cell ($row, $col) is outside the sheet (at most $(SheetCore.MAX_ROWS) rows and $(SheetCore.MAX_COLS) columns).",
        ),
    )
    s = _cached_store(ws)
    isempty(s.arrays) || _clear_arrays!(
        ws, s, row:row, col:col, "Writing to"; keep_spills=v === missing || v === nothing
    )
    old = cell_data(s, row, col)
    styles = get_odsfile(ws).styles
    d = if old === nothing
        (v === missing || v === nothing) && return v      # nothing to remove
        style, covered, cs, rs = _empty_cell_base(ws, row, col)
        encode_value(
            v,
            choose_style(styles, style, v),
            s.pool;
            colspan=cs,
            rowspan=rs,
            covered=covered != 0,
        )
    else
        encode_value(
            v,
            choose_style(styles, old.style, v),
            s.pool;
            colspan=old.colspan,
            rowspan=old.rowspan,
            covered=(old.flags & F_COVERED) != 0,
        )
    end
    store_set!(s, row, col, d)
    get_odsfile(ws).changed = true
    _after_cell_edit!(ws, row, col, old, d)
    _mark_dirty!(ws, row, col)
    return v
end

#
# Array formulas
#

function _covers(rows, cols, a::Union{CellRange,ArrayArea})
    return all(in(rows), row_number(a.start):row_number(a.stop)) &&
           all(in(cols), column_number(a.start):column_number(a.stop))
end

# A write to rows × cols replaces the array formulas it covers whole, so they are dropped; one it
# reaches only in part is an error, as LibreOffice refuses to change part of an array. One that spills
# goes with its first cell; a write to its other cells leaves it blocked (`_shrink_spill!`), or as it is
# with `keep_spills`, for a write that only empties them: the formula fills them again. `what` begins the
# message ("Writing to", which the cells follow).
function _clear_arrays!(
    ws::Worksheet,
    s::SheetStore,
    rows,
    cols,
    what::AbstractString;
    keep_spills::Bool=false,
)
    isempty(s.arrays) && return nothing
    whole = 0
    spills = ArrayArea[]
    for a in s.arrays
        (
            any(in(rows), row_number(a.start):row_number(a.stop)) &&
            any(in(cols), column_number(a.start):column_number(a.stop))
        ) || continue
        if a.spill && !_covers(rows, cols, a)
            push!(spills, a)
            continue
        end
        _covers(rows, cols, a) || throw(
            ODSError(
                "$what $(_block_text(rows, cols)) would change only part of the array formula in $a: " *
                "LibreOffice doesn't allow that. Change or delete the whole array.",
            ),
        )
        whole += 1
    end
    whole == 0 || filter!(a -> !_covers(rows, cols, a), s.arrays)
    for a in spills
        first_too = row_number(a.start) in rows && column_number(a.start) in cols
        (first_too || !keep_spills) && _shrink_spill!(ws, s, a, !first_too)
    end
    return nothing
end

# Empties the results of the formula that spills over `a`, but for its first cell's, and leaves it that
# cell alone as its area (`keep`), or none, when the formula itself goes. LibreOffice writes over what is
# in a formula's area when it opens a file, so a formula that something blocks can't keep one.
function _shrink_spill!(ws::Worksheet, s::SheetStore, a::ArrayArea, keep::Bool)
    i = findfirst(==(a), s.arrays)
    i === nothing && return nothing
    keep ? (s.arrays[i] = ArrayArea(a.start, a.start, true)) : deleteat!(s.arrays, i)
    _empty_results!(ws, a)
    return nothing
end

# Empties the cells of `a` but for its first.
function _empty_results!(ws::Worksheet, a::ArrayArea)
    for c in column_number(a.start):column_number(a.stop),
        r in row_number(a.start):row_number(a.stop)

        (r == row_number(a.start) && c == column_number(a.start)) ||
            _set_cell!(ws, r, c, missing)
    end
    return nothing
end

# Before a write to rows × cols: the array formulas it covers whole go, and one it reaches in part
# is an error (before anything is written), unless it spills: writing each cell then sees to that, as it
# depends on whether the cell is given anything.
function _clear_block_arrays!(ws::Worksheet, rows, cols)
    s = _cached_store(ws)
    (isempty(s.arrays) || isempty(rows) || isempty(cols)) && return nothing
    _clear_arrays!(ws, s, rows, cols, "Writing to"; keep_spills=true)
    return nothing
end

function _block_text(rows, cols)
    return if length(rows) == 1 && length(cols) == 1
        string(CellRef(first(rows), first(cols)))
    else
        string(
            CellRef(minimum(rows), minimum(cols)),
            ':',
            CellRef(maximum(rows), maximum(cols)),
        )
    end
end

# Writes the stored formula `f` as one array formula over rows × cols (ranges): the first cell holds
# it, and the area's other cells are emptied (LibreOffice fills them when it calculates). With `spill`,
# LibreOffice 27.2 and later fit the area to the results.
function _set_array_formula!(
    ws::Worksheet, rows::UnitRange{Int}, cols::UnitRange{Int}, f::String, spill::Bool
)
    s = _cached_store(ws)
    _clear_arrays!(ws, s, rows, cols, "The array formula in")
    for c in cols, r in rows
        (r == first(rows) && c == first(cols)) || _set_cell!(ws, r, c, missing)
    end
    _set_formula_cell!(ws, first(rows), first(cols), f)
    a = ArrayArea(
        CellRef(first(rows), first(cols)), CellRef(last(rows), last(cols)), spill
    )
    i = searchsortedfirst(
        s.arrays, a; by=x -> (row_number(x.start), column_number(x.start))
    )
    insert!(s.arrays, i, a)
    return nothing
end

"""
    getArrayFormulas(sheet) -> Vector{CellRange}

The areas of the sheet's array formulas, in order of their first cells: each is the range
that LibreOffice fills with the formula's results. [`getFormula`](@ref) on any of its cells
gives the formula in braces (`"{=A1:A3*2}"`).

```julia
setFormula(sh, "E1:E3"; val = "=A1:A3*2", array = true)
OpenDocumentSpreadsheets.getArrayFormulas(sh)   # [E1:E3]
```

Formulas that spill are not among them: see [`getSpillRanges`](@ref).
"""
function getArrayFormulas(ws::Worksheet)
    return CellRange[_range(a) for a in _store_for(ws).arrays if !a.spill]
end

"""
    getSpillRanges(sheet) -> Vector{CellRange}

The ranges of the sheet's formulas that spill, in order of their first cells, which hold the formulas:
each is the range the results filled when LibreOffice last saved the file, or the one given to
[`setFormula`](@ref) with `spill=true`. LibreOffice 27.2 and later fit it to the results when they open
the file; earlier versions fill it as it is. The range is one cell where other cells are in the way of
the results.

```julia
setFormula(sh, "E1:E3"; val = "=UNIQUE(A1:A9)", spill = true)
OpenDocumentSpreadsheets.getSpillRanges(sh)     # [E1:E3]
```
"""
function getSpillRanges(ws::Worksheet)
    return CellRange[_range(a) for a in _store_for(ws).arrays if a.spill]
end

# Whether a sheet as it is written holds a formula that spills (`loext:spill`). A sheet not read is copied
# as it is, and its file declares the prefix.
function _has_spills(xf::ODSFile)
    return any(_sheets(xf)) do ws
        return ws.store !== nothing && any(a -> a.spill, ws.store.arrays)
    end
end

"""
    setdata!(sheet, ref, value)
    setdata!(sheet, row, col, value)
    sheet[ref] = value
    sheet[row, col] = value

Write `value` into a cell, or into every cell of a range. The file must be writable
([`openods`](@ref) with `mode="rw"` or `"w"`, or [`newods`](@ref)).

- `value` may be a number, string, `Bool`, `Date`, `DateTime`, `Time`, a period (a
  duration), or `missing`/`nothing` to empty the cell.
- A matrix fills a range of its size.
- A vector fills a row (`dim=2`, the default) or a column (`dim=1`) from a cell, or a
  one-row or one-column range.
- `ref` takes the forms of [`getdata`](@ref): `"B2"`, `"B2:D4"`, `"Sheet1.B2"`, `"Sheet1!B2"`,
  integers and ranges, or a defined name that refers to cells on the sheet.
- `row` and `col` are integers, ranges such as `2:4`, or lists such as `[1, 3]`.
- With `:` for the rows or columns: `ws[3, :] = [1, 2, 3]` writes a vector
  along row 3 from column A, and `ws[:, 2] = v` down column B from row 1. Any other value
  fills the cells addressed, where `:` stands for the sheet's used columns or rows
  (`ws[3, :] = 0`, `ws[:, 2:3] = missing`, `ws[:] = 1`).

A cell keeps its style when that style's format fits the new value. Otherwise dates,
date-times, times and booleans get ISO formats, and numbers and text the `Default` style.
"""
function setdata!(ws::Worksheet, ref::CellRef, value)
    _require_writable(ws, "write to a cell")
    return _set_cell!(ws, row_number(ref), column_number(ref), value)
end
function setdata!(ws::Worksheet, row::Integer, col::Integer, value)
    return setdata!(ws, CellRef(row, col), value)
end

function setdata!(ws::Worksheet, ref::CellRef, value::AbstractVector, dim::Integer=2)
    _require_writable(ws, "write to a cell")
    dim in (1, 2) ||
        throw(ODSError("`dim` must be 1 (down a column) or 2 (along a row), not $dim."))
    r, c = row_number(ref), column_number(ref)
    n = length(value)
    if dim == 2
        _clear_block_arrays!(ws, r:r, c:(c + n - 1))
    else
        _clear_block_arrays!(ws, r:(r + n - 1), c:c)
    end
    for (k, x) in enumerate(value)
        dim == 2 ? _set_cell!(ws, r, c + k - 1, x) : _set_cell!(ws, r + k - 1, c, x)
    end
    return value
end

function setdata!(ws::Worksheet, ref::CellRef, value::AbstractMatrix)
    _require_writable(ws, "write to a cell")
    r, c = row_number(ref), column_number(ref)
    _clear_block_arrays!(ws, r:(r + size(value, 1) - 1), c:(c + size(value, 2) - 1))
    for j in axes(value, 2), i in axes(value, 1)
        _set_cell!(
            ws, r + i - first(axes(value, 1)), c + j - first(axes(value, 2)), value[i, j]
        )
    end
    return value
end

function setdata!(ws::Worksheet, rng::CellRange, value)
    _require_writable(ws, "write to a range")
    rows = row_number(rng.start):row_number(rng.stop)
    cols = column_number(rng.start):column_number(rng.stop)
    return _set_block!(ws, rows, cols, value)
end

# Writes `value` over rows × cols: a scalar fills them; a matrix must have their shape; a
# vector fills a one-row or one-column block.
function _set_block!(ws::Worksheet, rows, cols, value)
    _clear_block_arrays!(ws, rows, cols)
    if value isa AbstractMatrix
        size(value) == (length(rows), length(cols)) || throw(
            ODSError(
                "A $(size(value, 1))×$(size(value, 2)) matrix doesn't fit a $(length(rows))×$(length(cols)) range.",
            ),
        )
        for (j, c) in enumerate(cols), (i, r) in enumerate(rows)
            _set_cell!(
                ws,
                r,
                c,
                value[first(axes(value, 1)) + i - 1, first(axes(value, 2)) + j - 1],
            )
        end
    elseif value isa AbstractVector
        if length(rows) == 1 && length(cols) == length(value)
            for (k, c) in enumerate(cols)
                _set_cell!(ws, first(rows), c, value[firstindex(value) + k - 1])
            end
        elseif length(cols) == 1 && length(rows) == length(value)
            for (k, r) in enumerate(rows)
                _set_cell!(ws, r, first(cols), value[firstindex(value) + k - 1])
            end
        else
            throw(
                ODSError(
                    "A vector of $(length(value)) values doesn't fit a $(length(rows))×$(length(cols)) range: give a range of one row or one column of that length.",
                ),
            )
        end
    else
        for c in cols, r in rows
            _set_cell!(ws, r, c, value)
        end
    end
    return value
end

function setdata!(ws::Worksheet, s::SheetCellRef, value)
    return (do_sheet_names_match(ws, s); setdata!(ws, s.cellref, value))
end
function setdata!(ws::Worksheet, s::SheetCellRange, value)
    return (do_sheet_names_match(ws, s); setdata!(ws, s.rng, value))
end
function setdata!(
    ws::Worksheet,
    rng::Union{ColumnRange,RowRange,SheetColumnRange,SheetRowRange,NonContiguousRange},
    value,
)
    return throw(
        ODSError(
            "Writing to whole columns, whole rows or lists of ranges is not supported; give a cell or a cell range.",
        ),
    )
end

function setdata!(ws::Worksheet, ref::AbstractString, value)
    _require_writable(ws, "write to a cell")
    p = _plain_ref(ref)
    if p !== nothing
        is_valid_cellname(p) && return setdata!(ws, CellRef(p), value)
        is_valid_cellrange(p) && return setdata!(ws, CellRange(p), value)
    end
    typed = _tryparse_sheet_ref(ref)
    typed === nothing || return setdata!(ws, typed, value)
    # a defined name, the sheet's or the file's, that refers to cells; a name can't read
    # as a reference, so references are tried first: they need no names read
    dn = something(
        _find_name(_local_names(ws), ref),
        _find_name(_wb_names(get_odsfile(ws)), ref),
        Some(nothing),
    )
    dn === nothing && throw(ODSError("`$ref` is not a cell or cell range to write to."))
    v, _, isformula = _name_value(dn)
    (isformula || !is_defined_name_value_a_reference(v)) &&
        throw(ODSError("The defined name `$ref` is not a cell or cell range to write to."))
    # the cells the name refers to, on the sheet its reference names
    return setdata!(getsheet(get_odsfile(ws), v.sheet), v, value)
end
function setdata!(ws::Worksheet, ref::AbstractString, value::AbstractVector, dim::Integer)
    return setdata!(ws, CellRef(something(_plain_ref(ref), ref)), value, dim)
end

# indexed forms, as XLSX.jl
_as_range(x::Integer) = x:x
_as_range(x::AbstractVector{<:Integer}) = x
_as_range(x::AbstractRange{<:Integer}) = x

function Base.setindex!(
    ws::Worksheet,
    v,
    ref::Union{AbstractString,CellRef,CellRange,SheetCellRef,SheetCellRange},
)
    return setdata!(ws, ref, v)
end
function Base.setindex!(
    ws::Worksheet, v::AbstractVector, ref::Union{AbstractString,CellRef}; dim::Integer=2
)
    ref isa CellRef && return setdata!(ws, ref, v, dim)
    p = _plain_ref(ref)
    p !== nothing && is_valid_cellname(p) && return setdata!(ws, CellRef(p), v, dim)
    return setdata!(ws, ref, v)          # a range: the vector must fit it
end
function Base.setindex!(
    ws::Worksheet,
    v,
    r::Union{Integer,AbstractVector{<:Integer}},
    c::Union{Integer,AbstractVector{<:Integer}},
)
    _require_writable(ws, "write to a cell")
    if r isa Integer && c isa Integer
        v isa AbstractArray &&
            throw(ODSError("A single cell takes a single value, not a $(typeof(v))."))
        return _set_cell!(ws, Int(r), Int(c), v)
    end
    return setdata!(ws, r, c, v)
end

# Whole rows and columns with `:`, as XLSX.jl (src/write.jl `setdata!` with `Colon`, and the
# `setindex!` forms that call it, @ 0.13.4): a vector goes along one row from column A
# (`ws[row, :]`) or down one column from row 1 (`ws[:, col]`); any other value fills the
# cells addressed, where `:` stands for the sheet's used rows or columns (`get_dimension`,
# as the getters read them).
const _SetIndex = Union{Integer,AbstractVector{<:Integer}}

function setdata!(ws::Worksheet, rows::_SetIndex, cols::_SetIndex, v)
    _require_writable(ws, "write to a range")
    return _set_block!(ws, _as_range(rows), _as_range(cols), v)
end
function setdata!(ws::Worksheet, row::Integer, ::Colon, v::AbstractVector)
    return setdata!(ws, CellRef(row, 1), v, 2)
end
function setdata!(ws::Worksheet, ::Colon, col::Integer, v::AbstractVector)
    return setdata!(ws, CellRef(1, col), v, 1)
end
function setdata!(ws::Worksheet, rows::_SetIndex, ::Colon, v)
    _require_writable(ws, "write to a row")
    dim = get_dimension(ws)
    return _set_block!(
        ws, _as_range(rows), column_number(dim.start):column_number(dim.stop), v
    )
end
function setdata!(ws::Worksheet, ::Colon, cols::_SetIndex, v)
    _require_writable(ws, "write to a column")
    dim = get_dimension(ws)
    return _set_block!(ws, row_number(dim.start):row_number(dim.stop), _as_range(cols), v)
end
function setdata!(ws::Worksheet, ::Colon, v)
    _require_writable(ws, "write to a range")
    return setdata!(ws, get_dimension(ws), v)
end
setdata!(ws::Worksheet, ::Colon, ::Colon, v) = setdata!(ws, :, v)

Base.setindex!(ws::Worksheet, v, r::_SetIndex, ::Colon) = setdata!(ws, r, :, v)
Base.setindex!(ws::Worksheet, v, ::Colon, c::_SetIndex) = setdata!(ws, :, c, v)
Base.setindex!(ws::Worksheet, v, ::Colon, ::Colon) = setdata!(ws, :, v)
Base.setindex!(ws::Worksheet, v, ::Colon) = setdata!(ws, :, v)

#
# Formulas
#

"""
    setFormula(sheet, ref; val, raw=false, array=false, spill=false)
    setFormula(sheet, row, col; val, raw=false, array=false, spill=false)

Write a formula into a cell, or into every cell of a range. Over a range, `val` is the first cell's
formula, and its relative references shift from cell to cell, as when LibreOffice fills a range:
`"=A2*2"` over `D2:D4` gives `=A2*2`, `=A3*2` and `=A4*2`. Those with `\$` stay (`"=A2*\$B\$1"`).
`row` and `col` are integers, ranges such as `2:4`, or `:` for the sheet's used rows or columns.
`val` is in LibreOffice's notation, as [`getFormula`](@ref) gives it:
`"=SUM(B1:B3,'My sheet'.A1)"`. It is stored as OpenFormula (`of:=SUM([.B1:.B3];['My sheet'.A1])`).

A formula can refer to a table by name (`"=SUM(Sales[Qty])"`, `"=COUNTA(Sales[#All])"`), and, in a
cell of the table, without it: `"=[@Qty]*[@Price]"`, where `@` is the formula's own row. These are
stored as ranges (`[\$Data.\$B\$2:.\$B\$5]`), as LibreOffice saves them, and are the table's cells as
they are now: rows added later with [`appendtable!`](@ref) are not in them.

With `raw=true`, `val` is not translated, and must be a stored formula such as
`"of:=[.A1]*2"`. Over a range, its references shift too.

With `array=true`, the formula is one array formula over the whole range, as LibreOffice's
Ctrl+Shift+Enter enters it over a selection: LibreOffice fills the range with its results, for
example the values of `"=UNIQUE(A2:A20)"` or `"=A2:A9*B2:B9"`. The range must be the size of
the results: in a larger one LibreOffice shows `#N/A` in the cells left over, and a smaller one
shows only part of them. A range of one cell holds an array formula with one result, such as
`"=SUM(A2:A9*B2:B9)"`. The cells of an array formula can only be changed together: writing to
part of one is an error, and writing over all of it replaces it. See [`getArrayFormulas`](@ref).

With `spill=true`, the formula spills: LibreOffice 27.2 and later show its results in as many cells as
they need, whatever the size of the range given, or `#SPILL!` where other cells are in the way.
**Earlier versions fill exactly the range given**, as they do with `array=true`, so give the range you
expect the results to fill: over one cell, they show only the first result. The range's other cells are
emptied. Writing to the first cell later replaces the formula. Writing to another cell of the range
keeps what is written, and leaves the formula blocked, with one cell as its range; only emptying one
changes nothing, as the formula fills it again. See [`getSpillRanges`](@ref).

The cells' values are left empty: LibreOffice computes them when it opens the file. Returns the formula
as it is stored; over a range, the first cell's.

```julia
setFormula(sh, "D1"; val = "=SUM(A1:A4)")
setFormula(sh, "D2:D4"; val = "=A2*2")                       # =A2*2, =A3*2, =A4*2
setFormula(sh, 2:4, 4; val = "=A2*2")                        # the same
setFormula(sh, "E2:E4"; val = "=A2:A4*B2:B4", array = true)  # one formula, three results
setFormula(sh, "F2:F4"; val = "=UNIQUE(A2:A9)", spill = true)  # as many results as there are
```
"""
function setFormula(
    ws::Worksheet,
    ref::CellRef;
    val::AbstractString,
    raw::Bool=false,
    array::Bool=false,
    spill::Union{Nothing,Bool}=nothing,
)
    _require_writable(ws, "write a formula")
    _check_spill(array, spill)
    raw || (val = _structured_refs(val, ws, CellRange(ref, ref)))
    f = _stored_formula(val, raw)
    r, c = row_number(ref), column_number(ref)
    if array || spill === true
        _set_array_formula!(ws, r:r, c:c, f, spill === true)
    else
        _set_formula_cell!(ws, r, c, f)
    end
    return f
end
function setFormula(ws::Worksheet, row::Integer, col::Integer; kw...)
    return setFormula(ws, CellRef(row, col); kw...)
end

# Rows and columns as ranges, where `:` stands for the sheet's used rows or columns. Lists and
# step ranges are refused, as XLSX.jl does: a formula's references shift over one block of cells.
const _FormulaIndex = Union{Integer,AbstractVector{<:Integer},Colon}

function setFormula(ws::Worksheet, row::_FormulaIndex, col::_FormulaIndex; kw...)
    for x in (row, col)
        x isa Union{Integer,AbstractUnitRange,Colon} || throw(
            ODSError(
                "`setFormula` takes rows and columns as an integer, a range such as `2:4`, or `:`, " *
                "not `$x`: set the formula in each block of cells separately.",
            ),
        )
    end
    dim = get_dimension(ws)
    rows = row isa Colon ? (row_number(dim.start):row_number(dim.stop)) : row
    cols = col isa Colon ? (column_number(dim.start):column_number(dim.stop)) : col
    return setFormula(
        ws,
        CellRange(CellRef(first(rows), first(cols)), CellRef(last(rows), last(cols)));
        kw...,
    )
end
function setFormula(ws::Worksheet, ::Colon; kw...)
    return setFormula(ws, :, :; kw...)
end
function setFormula(
    ws::Worksheet,
    rng::CellRange;
    val::AbstractString,
    raw::Bool=false,
    array::Bool=false,
    spill::Union{Nothing,Bool}=nothing,
)
    _require_writable(ws, "write a formula")
    _check_spill(array, spill)
    one = array || spill === true                   # one formula over the range
    rows = row_number(rng.start):row_number(rng.stop)
    if !raw && occursin('[', val)
        tabs = _all_tables(get_odsfile(ws))
        given = val
        val = _structured_refs(given, ws, rng; tabs)
        # a reference to the formula's own row of a table needs every row to be in the table
        one || _structured_refs(given, ws, rng, last(rows); tabs)
    end
    f = _stored_formula(val, raw)
    cols = column_number(rng.start):column_number(rng.stop)
    if one
        _set_array_formula!(ws, rows, cols, f, spill === true)
    else
        _clear_block_arrays!(ws, rows, cols)
        for c in cols, r in rows
            _set_formula_cell!(
                ws,
                r,
                c,
                rewrite_formula(
                    f, CopyMove(r - first(rows), c - first(cols)), RefContext(ws.name)
                ),
            )
        end
    end
    return f
end

function _check_spill(array::Bool, spill::Union{Nothing,Bool})
    (array && spill === true) && throw(
        ODSError(
            "Give `array=true` or `spill=true`, not both: an array formula fills the range it is given, and " *
            "one that spills fills as many cells as its results need.",
        ),
    )
    return nothing
end

# `val` as stored: checked, and translated from LibreOffice's notation unless `raw`.
function _stored_formula(val::AbstractString, raw::Bool)
    f = raw ? String(val) : ui_to_openformula(val)
    raw &&
        !occursin(r"^[A-Za-z][A-Za-z0-9_.-]*:=", f) &&
        !startswith(f, "=") &&
        throw(
            ODSError(
                "A raw formula must start with its namespace and `=`, such as `of:=…`: got `$val`.",
            ),
        )
    _check_xml_text(f)
    return f
end

# Writes the stored formula `f` into cell (r, c), keeping its style and merge.
function _set_formula_cell!(ws::Worksheet, r::Int, c::Int, f::String)
    s = _cached_store(ws)
    isempty(s.arrays) || _clear_arrays!(ws, s, r:r, c:c, "Writing a formula to")
    old = cell_data(s, r, c)
    style, covered, cs, rs = if old === nothing
        _empty_cell_base(ws, r, c)
    else
        (old.style, old.flags & F_COVERED, old.colspan, old.rowspan)
    end
    d = CellData(CK_EMPTY, covered, style, UInt64(0), NO_TEXT, intern!(s.pool, f), cs, rs)
    store_set!(s, r, c, d)
    get_odsfile(ws).changed = true
    _after_cell_edit!(ws, r, c, old, d)
    _mark_dirty!(ws, r, c)
    return nothing
end
function setFormula(
    ws::Worksheet,
    ref::Union{AbstractString,CellRef,CellRange,Colon},
    val::AbstractString;
    kw...,
)
    return setFormula(ws, ref; val, kw...)
end
function setFormula(
    ws::Worksheet, row::_FormulaIndex, col::_FormulaIndex, val::AbstractString; kw...
)
    return setFormula(ws, row, col; val, kw...)
end
function setFormula(ws::Worksheet, ref::AbstractString; kw...)
    p = _plain_ref(ref)
    if p !== nothing
        is_valid_cellname(p) && return setFormula(ws, CellRef(p); kw...)
        is_valid_cellrange(p) && return setFormula(ws, CellRange(p); kw...)
    end
    typed = parse_sheet_ref(ref)
    do_sheet_names_match(ws, typed)
    typed isa SheetCellRef && return setFormula(ws, typed.cellref; kw...)
    typed isa SheetCellRange && return setFormula(ws, typed.rng; kw...)
    return throw(ODSError("`$ref` is not a cell or cell range for a formula."))
end
