# LibreOffice's reference notation, `ODFStyle`, as LibreOffice writes it: `Sheet1.A1`,
# `'My sheet'.A1:B2`, `'It''s'.A1`, `$'S'.$A$1`, `'S'.A1:'S'.B2`, `'S'.A:C`, `'S'.2:4`, and lists
# joined by `~`. Also accepted: lists joined by `,`, and Excel's `!` in place of `.`.
#
# The shared core (SheetCore) defines the reference types, parametric in their notation, and
# Excel's notation. This package adds its own: the style type, and methods of the core's
# `_sheet_prefix`, `_list_separator`, string constructors and `parse_sheet_ref` for it, which
# extend the core's functions on a type of this package's (records/core-migration.md).
# Moved here from the core on 2026-12-07, unchanged but for the qualified names.

# CellRange, ColumnRange, RowRange, SpreadsheetError and the is_valid_* names are the core's,
# imported in OpenDocumentSpreadsheets.jl; CellRef is bound in corenames.jl, after this file.

"""
    ODFStyle <: RefStyle

LibreOffice's notation: `Sheet1.A1`, `'My sheet'.A1:B2`, `'My sheet'.A:C`, lists of
ranges joined by `~`. Parsing also accepts absolute marks (`\$Sheet1.\$A\$1`), a sheet named on
both ends of a range (`'S'.A1:'S'.B2`), lists joined by `,`, and the `!` form other spreadsheet
programs use.
"""
struct ODFStyle <: SheetCore.RefStyle end

# How a reference in this notation is written: `'My sheet'.A1`, lists joined by `~`. LibreOffice
# quotes the same sheet names Excel does, so both use `quoteit`.
function SheetCore._sheet_prefix(::Type{ODFStyle}, sheet::AbstractString)
    return string(SheetCore.quoteit(sheet), ".")
end
SheetCore._list_separator(::Type{ODFStyle}) = "~"

#
# Parsing
#

# Split `s` at the characters in `seps` that are outside single-quoted sheet names.
function _split_unquoted(s::AbstractString, seps)::Vector{String}
    parts = String[]
    buf = IOBuffer()
    inq = false
    for c in s
        if c == '\''
            inq = !inq            # a doubled '' inside a name toggles twice
        elseif !inq && c in seps
            push!(parts, String(take!(buf)))
            continue
        end
        print(buf, c)
    end
    inq && throw(SpreadsheetError("Unbalanced quote in the reference `$s`."))
    push!(parts, String(take!(buf)))
    return parts
end

# One end of an area, such as `$'My sheet'.$A$1`, `Sheet1!A1` or `B2`: the sheet name
# (unquoted; `nothing` if none is given) and the reference with its `$` marks removed.
function _odf_split_end(a::AbstractString)::Tuple{Union{Nothing,String},String}
    a = strip(a)
    isempty(a) && throw(SpreadsheetError("Empty reference."))
    rest = if startswith(a, '$')
        SubString(a, nextind(a, firstindex(a)))
    else
        SubString(a, firstindex(a))
    end
    if startswith(rest, '\'')
        name = IOBuffer()
        j = nextind(rest, firstindex(rest))
        while true
            j > lastindex(rest) &&
                throw(SpreadsheetError("Unbalanced quote in the reference `$a`."))
            c = rest[j]
            if c == '\''
                k = nextind(rest, j)
                if k <= lastindex(rest) && rest[k] == '\''     # '' is a quote in the name
                    print(name, '\'')
                    j = nextind(rest, k)
                    continue
                end
                j = k
                break
            end
            print(name, c)
            j = nextind(rest, j)
        end
        (j <= lastindex(rest) && rest[j] in ('.', '!')) ||
            throw(SpreadsheetError("Expected `.` after the sheet name in `$a`."))
        return String(take!(name)),
        replace(String(SubString(rest, nextind(rest, j))), "\$" => "")
    end
    # unquoted: the name ends at the last `!`, or else at the last `.`
    k = findlast('!', rest)
    k === nothing && (k = findlast('.', rest))
    k === nothing && return nothing, replace(String(rest), "\$" => "")
    name = String(SubString(rest, firstindex(rest), prevind(rest, k)))
    isempty(name) &&
        return nothing, replace(String(SubString(rest, nextind(rest, k))), "\$" => "")
    return name, replace(String(SubString(rest, nextind(rest, k))), "\$" => "")
end

# A reference without a sheet, as the type it names.
function _classify_ref(r::AbstractString, orig::AbstractString)
    is_valid_cellname(r) && return SheetCore.CellRef(r)
    is_valid_cellrange(r) && return CellRange(r)
    is_valid_column_range(r) && return ColumnRange(r)
    occursin(SheetCore.RGX_ROW_RANGE, r) && is_valid_row_range(r) && return RowRange(r)
    return throw(SpreadsheetError("`$orig` is not a valid reference."))
end

# One area in ODFStyle: its sheet (or `nothing`) and what it refers to.
function _odf_parse_area(a::AbstractString)
    ends = _split_unquoted(a, (':',))
    length(ends) > 2 && throw(SpreadsheetError("`$a` is not a valid reference."))
    sheet, r1 = _odf_split_end(ends[1])
    length(ends) == 1 && return sheet, _classify_ref(r1, a)
    sheet2, r2 = _odf_split_end(ends[2])
    sheet2 === nothing ||
        sheet2 == something(sheet, sheet2) ||
        throw(SpreadsheetError("`$a` spans two sheets, which is not supported."))
    sheet === nothing && (sheet = sheet2)
    return sheet, _classify_ref(r1 * ":" * r2, a)
end

function _odf_sheet_area(a::AbstractString, want::Type, what::AbstractString)
    sheet, x = _odf_parse_area(a)
    sheet === nothing &&
        throw(SpreadsheetError("`$a` has no sheet name; write it as `Sheet1.$(strip(a))`."))
    x isa want || throw(SpreadsheetError("`$a` is not a valid $what."))
    return sheet, x
end

function SheetCore.SheetCellRef{ODFStyle}(n::AbstractString)
    return SheetCore.SheetCellRef{ODFStyle}(
        _odf_sheet_area(n, SheetCore.CellRef, "cell reference")...
    )
end
function SheetCore.SheetCellRange{ODFStyle}(n::AbstractString)
    return SheetCore.SheetCellRange{ODFStyle}(
        _odf_sheet_area(n, CellRange, "cell range")...
    )
end
function SheetCore.SheetColumnRange{ODFStyle}(n::AbstractString)
    return SheetCore.SheetColumnRange{ODFStyle}(
        _odf_sheet_area(n, ColumnRange, "column range")...
    )
end
function SheetCore.SheetRowRange{ODFStyle}(n::AbstractString)
    return SheetCore.SheetRowRange{ODFStyle}(_odf_sheet_area(n, RowRange, "row range")...)
end

# A list of cells and ranges on one sheet. Areas after the first may leave the sheet out.
function SheetCore.NonContiguousRange{ODFStyle}(
    v::AbstractString
)::SheetCore.NonContiguousRange{ODFStyle}
    items = _split_unquoted(v, ('~', ','))
    sheet = nothing
    areas = Vector{Union{SheetCore.CellRef,CellRange}}()
    for it in items
        s, x = _odf_parse_area(it)
        x isa Union{SheetCore.CellRef,CellRange} || throw(
            SpreadsheetError(
                "`$v`: a list of ranges holds cells and cell ranges only, not `$(strip(it))`.",
            ),
        )
        if sheet === nothing
            s === nothing && throw(SpreadsheetError("`$v` has no sheet name."))
            sheet = s
        elseif s !== nothing && s != sheet
            throw(SpreadsheetError("`$v`: all the areas must be on the same sheet."))
        end
        push!(areas, x)
    end
    return SheetCore.NonContiguousRange{ODFStyle}(sheet, areas)
end

function SheetCore.parse_sheet_ref(::Type{ODFStyle}, s::AbstractString)
    length(_split_unquoted(s, ('~', ','))) > 1 &&
        return SheetCore.NonContiguousRange{ODFStyle}(s)
    sheet, x = _odf_parse_area(s)
    sheet === nothing && throw(SpreadsheetError("`$s` has no sheet name."))
    x isa SheetCore.CellRef && return SheetCore.SheetCellRef{ODFStyle}(sheet, x)
    x isa CellRange && return SheetCore.SheetCellRange{ODFStyle}(sheet, x)
    x isa ColumnRange && return SheetCore.SheetColumnRange{ODFStyle}(sheet, x)
    return SheetCore.SheetRowRange{ODFStyle}(sheet, x)
end
