# Formula results that go out of date: `clearFormulaValues`.
#
# Its name, forms and return value follow XLSX.jl's. The package can't calculate formulas, so a
# file keeps the results LibreOffice saved, and LibreOffice doesn't calculate an ODF file's
# formulas again when it opens it, unless its settings say so or a formula has no result. (It does calculate array formulas, and
# numbers in cells without a style of their own: tested with LibreOffice 26.8.)

"""
    clearFormulaValues(ods::ODSFile) -> Int
    clearFormulaValues(sheet) -> Int
    clearFormulaValues(sheet, ref) -> Int
    clearFormulaValues(sheet, rows, cols) -> Int
    clearFormulaValues(ods::ODSFile, "Sheet1.B2:B10") -> Int

Remove the results saved with formulas, and return the number of formulas that had one. The
formulas and formats stay. The cells read as `missing`, and are saved without a result, so
LibreOffice calculates them when it opens the file. The file must be writable.

A formula's result is the one LibreOffice last saved. After a change to the cells the formula uses,
the result may be out of date, and by default LibreOffice shows many such results as they are when it
opens the file (Excel calculates them all again).
So [`writeods`](@ref) and [`saveods`](@ref) leave out every result once an edit may have put one out of
date. This function removes them from the file open in memory too, and from a file not edited.

`ref` is a cell, a range, whole columns (`"B:D"`) or rows (`"2:5"`), several of these separated by
commas, or a defined name; `rows` and `cols` are numbers, ranges or `:`. Only formulas in those cells
are cleared, not others that use them. An array formula loses all its results if any of its cells is
in `ref`. Values that aren't a formula's are never removed.

!!! warning "Clear the whole file, not only some cells"
    With `=A1*2` in B1 and `=B1+1` in C1, a change to A1 puts both out of date. Clearing only B1
    leaves the old result in C1.
    Only `clearFormulaValues(ods)` is sure to leave no old result anywhere. It removes those that
    were still right too, and nothing but a spreadsheet program can give them back.

```julia
setFormula(sh, "D1"; val = "=SUM(A1:A4)")
clearFormulaValues(ods)               # every formula in the file
clearFormulaValues(sh)                # or a sheet's
clearFormulaValues(sh, "D1:D20")      # or some cells'
```

See also [`writeods`](@ref), [`setFormula`](@ref), [`getFormula`](@ref).
"""
function clearFormulaValues end

function clearFormulaValues(xf::ODSFile)
    _require_writable(xf, "clear formula values")
    return sum(clearFormulaValues, _sheets(xf); init=0)
end
clearFormulaValues(ws::Worksheet) = clearFormulaValues(ws, :)
function clearFormulaValues(ws::Worksheet, target...)
    _require_writable(ws, "clear formula values")
    return _clear_formula_values!(ws, _sheet_areas(ws, target...))
end
function clearFormulaValues(xf::ODSFile, ref::AbstractString)
    _require_writable(xf, "clear formula values")
    n = 0
    for (ws, blocks) in format_targets(xf, ref)
        _require_writable(ws, "clear formula values")
        n += _clear_formula_values!(ws, _Area[_block_area(b) for b in blocks])
    end
    return n
end

# Clears the results of the formulas in `areas`, and of the array formulas that reach into them.
# Returns how many had one. `undo`, if given, gets each cell emptied: (row, column, what it held).
function _clear_formula_values!(ws::Worksheet, areas::Vector{_Area}, undo=nothing)
    s = _cached_store(ws)
    matrices = Dict((row_number(a.start), column_number(a.start)) => a for a in s.arrays)
    # the cells first, as clearing one changes the rows gone through
    cells = Tuple{Int,Int}[]
    for rd in s.rows, run in rd.runs
        (has_formula(run.data) && run.data.kind !== CK_EMPTY) || continue
        for (rows, cols) in areas,
            r in intersect(Int(rd.row):_lastrow(rd), rows),
            c in intersect(Int(run.col):_lastcol(run), cols)

            haskey(matrices, (r, c)) || push!(cells, (r, c))
        end
    end
    n = count(rc -> _clear_result!(ws, s, rc..., undo), cells)      # (a cell in two areas is cleared once)
    for a in values(matrices)
        rows, cols = row_number(a.start):row_number(a.stop),
        column_number(a.start):column_number(a.stop)
        any(b -> !isdisjoint(rows, b[1]) && !isdisjoint(cols, b[2]), areas) || continue
        had = false
        for c in cols, r in rows
            had |= _clear_result!(ws, s, r, c, undo)
        end
        n += had
    end
    return n
end

# Empties cell (r, c), keeping its formula, style and merge. False if it had no value.
function _clear_result!(ws::Worksheet, s::SheetStore, r::Int, c::Int, undo)
    old = cell_data(s, r, c)
    (old === nothing || old.kind === CK_EMPTY) && return false
    d = if has_formula(old)
        CellData(
            CK_EMPTY,
            old.flags & F_COVERED,
            old.style,
            UInt64(0),
            NO_TEXT,
            old.formula,
            old.colspan,
            old.rowspan,
        )
    else
        nothing
    end
    undo === nothing || push!(undo, (r, c, old))
    store_set!(s, r, c, d)
    _after_cell_edit!(ws, r, c, old, d)
    _mark_dirty!(ws, r, c)
    return true
end

#
# Saving an edited file without the results that may be out of date
#

# Whether edits may have put the saved results of formulas out of date. Hiding rows matters only to
# two functions, which can leave hidden rows out.
function _results_out_of_date(xf::ODSFile)
    return !isnewfile(xf) && (
        xf.changed || (
            xf.rowshidden &&
            (occursin("SUBTOTAL(", xf.content) || occursin("AGGREGATE(", xf.content))
        )
    )
end

# Runs `f`, which saves the file, with every formula's result removed, and then puts them back: the
# file open in memory still reads as it did.
function _without_results(f, xf::ODSFile)
    undone = Tuple{Worksheet,Vector{Tuple{Int,Int,CellData}},Dict{Int,Int}}[]
    try
        for ws in _sheets(xf)
            # a sheet without formulas is not read for this
            ws.store === nothing &&
                !occursin("table:formula", XML.sourcetext(ws.entry.node)) &&
                continue
            undo = Tuple{Int,Int,CellData}[]
            push!(undone, (ws, undo, Dict(r => length(cs) for (r, cs) in ws.dirty)))
            _clear_formula_values!(
                ws, _Area[(1:SheetCore.MAX_ROWS, 1:SheetCore.MAX_COLS)], undo
            )
        end
        return f()
    finally
        for (ws, undo, dirty) in undone
            s = _cached_store(ws)
            for (r, c, d) in undo
                store_set!(s, r, c, d)
                _after_cell_edit!(ws, r, c, nothing, d)
            end
            filter!(((r, _),) -> haskey(dirty, r), ws.dirty)     # the cells edited before
            foreach(((r, cs),) -> resize!(cs, dirty[r]), ws.dirty)
        end
    end
end
