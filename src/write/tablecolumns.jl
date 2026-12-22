# Renaming and adding a table's columns, and changing the cells it covers: XLSX.jl's `renamecolumn!`,
# `addtablecolumn!` and `resizetable!` on LibreOffice's database ranges (write/dbtables.jl):
#   - a column's name is what its header cell shows, so renaming one writes that cell. Formulas hold
#     ranges, not names, so none changes
#   - a range's filter, sort and subtotals number its columns from its left edge (from 0), so they are
#     renumbered when that edge moves
# After XLSX.jl's src/tablecolumns.jl (names, arguments, checks and messages), MIT License, Copyright (c)
# 2018-2026 Felipe Noronha Tavares and other contributors.

# Whether a cell holds nothing: no value (or ""), and no formula (one not yet calculated has no value).
function _is_blank_cell(ws::Worksheet, r::Int, c::Int)
    return getFormula(ws, r, c) === nothing &&
           (v=getdata(ws, r, c); v === missing || v == "")
end

"""
    renamecolumn!(t::Table, old => new) -> Table
    renamecolumn!(sheet, name | id, old => new) -> Table

Rename a column of a table: `old` is its name or its position in the table, and `new` its new name,
which no other column of the table may have (ignoring case). The new name is written into the
header cell, so the table must have a header row. Writing the header cell yourself does the same.

Formulas don't change: those written with the column's name (`Sales[Amount]`) are stored as ranges. The
file must be writable.

```julia
sh["E1:F3"] = ["Region" "Amount"; "North" 1200; "South" 950]
t = addtable!(sh, "E1:F3"; name = "Sales")
t = renamecolumn!(t, "Amount" => "Revenue")
renamecolumn!(sh, "Sales", 1 => "Area")
```
"""
renamecolumn!(t::Table, change::Pair) = _renamecolumn!(_resolve(t), change)
function renamecolumn!(ws::Worksheet, name::Union{AbstractString,Integer}, change::Pair)
    return _renamecolumn!(table(ws, name), change)
end
function _renamecolumn!(t::Table, (old, new)::Pair)
    _require_writable(t.sheet, "rename a table column")
    old isa Union{AbstractString,Symbol,Integer} || throw(
        ODSError("A table column is given by its name or position, not `$(repr(old))`.")
    )
    new isa AbstractString ||
        throw(ODSError("A table column's new name must be a string, not `$(repr(new))`."))
    i = _table_column(t, old)
    _check_column_name(t, new, i)
    _set_cell!(t.sheet, row_number(t.ref.start), _col0(t) + i - 1, String(new))
    return _resolve(t)
end

# Whether `new` can be the name of a column of `t`: its column `i`, or a new one.
function _check_column_name(t::Table, new::AbstractString, i::Int=0)
    t.has_header_row || throw(
        ODSError("Table `$(t.name)` has no header row, so its columns can't be named.")
    )
    isempty(new) && throw(ODSError("A table column's name can't be empty."))
    _check_xml_text(new)
    any(j -> j != i && uppercase(t.columns[j]) == uppercase(new), eachindex(t.columns)) &&
        throw(ODSError("Table `$(t.name)` already has a column `$new`."))
    return nothing
end

"""
    resizetable!(t::Table, ref) -> Table
    resizetable!(sheet, name | id, ref) -> Table

Change the cells a table covers to `ref` (`"A1:E20"`). The table's first row must stay where it is, and
`ref` must overlap the table.

- Cells taken in keep their contents. Those in the header row name the new columns: an empty one is
  given the name `Column1`, `Column2`, …, and one with the name of another column has a number added
  (`Amount2`).
- Cells left out keep their contents too, but are no longer part of the table. A filter or sort on a
  column left out is removed from the table; rows it hid stay hidden.

If the table has a totals row, it stays the table's last row. When the table grows, `ref` includes
it. When `ref` ends above it, the last row of `ref` is the last data row, and the totals row goes just
below. The cells it moves over must be empty. Its functions are written again over the new data rows,
and its custom formulas' references to all the old data rows are made to fit the new ones.

Other formulas that refer to the table keep the ranges they were stored with. As in
LibreOffice, the table may overlap other tables and merged cells. The file must be writable; an error
leaves it as it was.

```julia
sh["E1:F3"] = ["Region" "Amount"; "North" 1200; "South" 950]
t = addtable!(sh, "E1:F3"; name = "Sales")
t = resizetable!(t, "E1:H20")
```

To add rows or a column with their data, see [`appendtable!`](@ref) and [`addtablecolumn!`](@ref).
"""
function resizetable!(t::Table, ref::Union{AbstractString,CellRange})
    return _resizetable!(_resolve(t), _table_range(ref))
end
function resizetable!(
    ws::Worksheet, name::Union{AbstractString,Integer}, ref::Union{AbstractString,CellRange}
)
    return _resizetable!(table(ws, name), _table_range(ref))
end

# `name`: the name of a column added, or `nothing` to take new columns' names from their header cells.
function _resizetable!(t::Table, ref::CellRange; name::Union{Nothing,String}=nothing)
    ws = t.sheet
    xf = get_odsfile(ws)
    _require_writable(ws, "resize a table")
    xf.changed = true                # a formula can use the table's name
    top, bottom = row_number(ref.start), row_number(ref.stop)
    left, right = column_number(ref.start), column_number(ref.stop)
    c0, c9, old = _col0(t), column_number(t.ref.stop), row_number(t.ref.stop)
    what = "Can't resize table `$(t.name)` (`$(t.ref)`) to `$(_db_cell(top, left)):$(_db_cell(bottom, right))`"
    top == row_number(t.ref.start) ||
        throw(ODSError("$what: its first row must stay row $(row_number(t.ref.start))."))
    left <= c9 && c0 <= right || throw(ODSError("$what: the two must overlap."))
    # a range that ends above the totals row ends with the last data row
    if t.has_totals_row
        bottom >= _first_data_row(t) ||
            throw(ODSError("$what: a table with a totals row must have a data row."))
        bottom < old && (bottom += 1)
    end
    (bottom, left, right) == (old, c0, c9) && return t

    # the cells the totals row moves over, or takes in, must be empty
    moved = t.has_totals_row && bottom != old
    if t.has_totals_row
        for r in (bottom > old ? ((old + 1):bottom) : (bottom:bottom)), c in left:right
            bottom == old && c0 <= c <= c9 && continue
            _is_blank_cell(ws, r, c) || throw(
                ODSError(
                    "$what: its totals row would take the place of cell $(_db_cell(r, c)), which isn't empty. Clear it, or remove the totals row with `deletetotals!` first.",
                ),
            )
        end
    end
    totals = moved ? _read_totals(t) : nothing
    a, b = _first_data_row(t), _last_data_row(t)

    if t.has_header_row
        taken = Set(uppercase(t.columns[c - c0 + 1]) for c in max(left, c0):min(right, c9))
        for c in left:right
            c0 <= c <= c9 && continue
            v = getdata(ws, top, c)
            # a formula not yet calculated names its column once it is
            name === nothing &&
                (v === missing || v == "") &&
                !_is_blank_cell(ws, top, c) &&
                continue
            given = if name !== nothing
                name
            elseif v === missing
                ""
            else
                string(v)
            end
            n = _new_column_name(given, taken)
            push!(taken, uppercase(n))
            (name === nothing && n == given) || _set_cell!(ws, top, c, n)
        end
    end
    if moved
        for c in c0:c9
            _set_cell!(ws, old, c, missing)
        end
    end
    m = _db_model!(xf, _db_of(t))
    m.c1, m.r2, m.c2 = left, bottom, right
    m.xml = _move_db_fields(m.xml, i -> left <= c0 + i <= right ? c0 + i - left : nothing)
    t = _resolve(t)
    moved && _write_totals!(t, [x for x in totals if left <= x[1] <= right], a, b, c0:c9)
    return _resolve(t)
end

# `name` for a new column, with a number added if it is empty or among those `taken` (upper case).
function _new_column_name(name::String, taken::Set{String})
    isempty(name) || uppercase(name) in taken || return name
    base, k = isempty(name) ? ("Column", 1) : (name, 2)
    while uppercase("$base$k") in taken
        k += 1
    end
    return "$base$k"
end

# A database range's element with the columns its filter, sort and subtotals name renumbered by `f` (from
# 0; `nothing` for a column gone, whose condition goes with it), and what that leaves empty removed.
function _move_db_fields(xml::String, f)
    occursin("field-number=", xml) || return xml
    for tag in ("filter-condition", "sort-by", "subtotal-field", "subtotal-rule")
        xml = replace(
            xml,
            Regex("<table:$tag\\b[^>]*?(?:/>|>.*?</table:$tag>)", "s") => function (x)
                e = findfirst('>', x)
                m = match(
                    r"\btable:(?:group-by-)?field-number=\"(\d+)\"", SubString(x, 1, e)
                )
                m === nothing && return x
                i = f(parse(Int, m[1]))
                i === nothing && return ""
                d = m.offsets[1]
                return string(
                    SubString(x, 1, d - 1), i, SubString(x, d + ncodeunits(m[1]))
                )
            end,
        )
    end
    while true
        new = replace(
            xml,
            r"<table:(filter-and|filter-or|filter|sort|subtotal-rules)(?:\s[^>]*)?>\s*</table:\1>" => "",
        )
        new == xml && return new
        xml = new
    end
end

"""
    addtablecolumn!(t::Table, column; values=nothing, formula=nothing) -> Table
    addtablecolumn!(sheet, name | id, column; values=nothing, formula=nothing) -> Table

Add a column named `column` at the right of a table. Give `values`, a vector with one value for each
data row, or `formula`, written into each data row as [`setFormula`](@ref) writes one over a range: in
the first as given, its relative references shifted for the others. With neither, the new cells are
empty.

The cells just right of the table, from its first row to its last, must be empty, and no other column
may have the name (ignoring case). To put a column inside a table, use [`insertColumns`](@ref), which
moves the rest of the sheet too, and write its header. The file must be writable; an error leaves the
table as it was.

LibreOffice has no calculated columns: rows added later don't get the formula.

```julia
sh["E1:F3"] = ["Region" "Amount"; "North" 1200; "South" 950]
t = addtable!(sh, "E1:F3"; name = "Sales")
t = addtablecolumn!(t, "Tax"; formula = "=[@Amount]*0.2")
t = addtablecolumn!(t, "Checked"; values = [true, false])
```

See also [`resizetable!`](@ref), [`settotals!`](@ref).
"""
function addtablecolumn!(t::Table, column::AbstractString; kw...)
    return _addtablecolumn!(_resolve(t), String(column); kw...)
end
function addtablecolumn!(
    ws::Worksheet, name::Union{AbstractString,Integer}, column::AbstractString; kw...
)
    return _addtablecolumn!(table(ws, name), String(column); kw...)
end
function _addtablecolumn!(
    t::Table, column::String; values=nothing, formula::Union{Nothing,AbstractString}=nothing
)
    ws = t.sheet
    _require_writable(ws, "add a table column")
    values === nothing ||
        formula === nothing ||
        throw(ODSError("Give a new table column `values` or a `formula`, not both."))
    _check_column_name(t, column)
    a, b = _first_data_row(t), _last_data_row(t)
    n = max(0, b - a + 1)
    if values !== nothing
        values isa Union{AbstractVector,Tuple} || throw(
            ODSError(
                "A new table column's `values` must be a vector, not `$(typeof(values))`.",
            ),
        )
        length(values) == n || throw(
            ODSError(
                "Table `$(t.name)` has $n data rows, but `values` has $(length(values)).",
            ),
        )
        pool = TextPool()                        # each value can be written: checked before any is
        foreach(
            v -> encode_value(v isa RichTextString ? v.text : v, Int32(0), pool), values
        )
    end
    col = column_number(t.ref.stop) + 1
    col > SheetCore.MAX_COLS && throw(
        ODSError(
            "Can't add a column to table `$(t.name)`: it already reaches the sheet's last column.",
        ),
    )
    for r in row_number(t.ref.start):row_number(t.ref.stop)
        _is_blank_cell(ws, r, col) || throw(
            ODSError(
                "Can't add a column to table `$(t.name)`: cell $(_db_cell(r, col)) isn't empty. Clear it, use `resizetable!` to take in the cells there, or `insertColumns` to make room.",
            ),
        )
    end
    ref = CellRange(t.ref.start, CellRef(row_number(t.ref.stop), col))
    if formula !== nothing
        isempty(strip(chopprefix(strip(formula), "="))) &&
            throw(ODSError("A new table column's `formula` can't be empty."))
        n == 0 && throw(ODSError("Table `$(t.name)` has no data rows for a `formula`."))
        # the references are to the table with its new column
        new = Table(
            t.id,
            t.name,
            t.display_name,
            ref,
            [t.columns; column],
            t.has_header_row,
            t.has_totals_row,
            nothing,
            ws,
            t.filterButtons,
        )
        tabs = Table[x.id == t.id ? new : x for x in _all_tables(get_odsfile(ws))]
        startswith(strip(formula), '=') || (formula = "=" * formula)
        formula = _structured_refs(formula, ws, CellRange(a, col, b, col); tabs)
        setFormula(ws, CellRange(a, col, b, col); val=formula)      # checked before it writes
    elseif values !== nothing
        for (r, v) in zip(a:b, values)
            _set_cell!(ws, r, col, v)
        end
    end
    return _resizetable!(t, ref; name=column)
end
