```@meta
CurrentModule = OpenDocumentSpreadsheets
```

# Database ranges

A database range is LibreOffice's named block of rows under a header row (Data ▸ Define Range), with
filter buttons on its header. The functions for database ranges call one a *table*: [`addtable!`](@ref),
[`table`](@ref), [`settotals!`](@ref) and the type [`Table`](@ref).

This is a narrower sense than [`readtable`](@ref)'s, which reads any block of rows under a header
row, whether it is a database range or not (see the [Tutorial](../tutorial/tutorial.md#Reading-a-table)).
Given `table_name`, `readtable` reads a database range by its name instead.

Adding or changing a database range needs a file open for writing (`mode="rw"`, or made by
[`newods`](@ref)); [`table`](@ref) and the readers also work on files opened for reading.

```julia
using OpenDocumentSpreadsheets

ods = newods("Sales")
sh = ods["Sales"]
sh["A1:C1"] = ["Region" "Product" "Revenue"]
rows = [("North", "Tea", 1200), ("South", "Cake", 950), ("East", "Tea", 1430),
        ("West", "Soup", 610), ("North", "Cake", 880), ("South", "Soup", 1020)]
for (i, r) in enumerate(rows)
    sh[i+1, 1] = r[1]; sh[i+1, 2] = r[2]; sh[i+1, 3] = r[3]
end
setColumnWidth(sh, "A:C"; width = 12)

t = addtable!(sh, "A1:C7"; name = "Sales")
settotals!(t, "Region" => "Total", "Revenue" => :sum)     # a totals row under the range
writeods("sales.ods", ods)
```

```@raw html
<!-- shot: tables cells=4x9 -->
```
![A database range of six sales rows with filter buttons on its Region, Product and Revenue headers, and a totals row reading Total and 6090](../images/tables.png)

## Working with a range

```julia
appendtable!(t, (Region = ["East"], Product = ["Cake"], Revenue = [700]))   # rows added inside it
gettablerange(t, "Revenue")                     # the column's data cells
OpenDocumentSpreadsheets.table(ods, "Sales")    # the range, by name
writeods("sales.ods", ods; overwrite = true)

readtable("sales.ods", "Sales"; table_name = "Sales")         # read it by name
people = (Name = ["Ann", "Bob"], Team = ["North", "South"])     # or a DataFrame
writetable("people.ods", people; sheetname = "People", as_table = true, table_name = "People",
           overwrite = true)
```

## Columns and size

```julia
t = OpenDocumentSpreadsheets.table(ods, "Sales")
t = renamecolumn!(t, "Revenue" => "Income")                       # writes the header cell
t = addtablecolumn!(t, "Tax"; formula = "=[@Income]*0.2")         # each row's own Income
t = addtablecolumn!(t, "Checked")                                 # or values = [true, false, …]
t = resizetable!(t, "A1:E12")                                     # more rows; the totals row stays last
deletetable!(t)                                                   # the range, not its cells
```

- [`addtablecolumn!`](@ref) adds a column at the right, where the cells must be empty. For one inside
  the range, use [`insertColumns`](@ref) and write its header.
- [`resizetable!`](@ref) changes the cells the range covers. Its first row stays where it is. Cells
  taken in or left out keep their contents.
- Formulas elsewhere that refer to the range are cell references, and don't change with it.

## LibreOffice's database ranges

- A range's name is formed as a named range's is, but is apart from them.
- Ranges may overlap, and a range may be its header row alone.
- A totals row's settings are read from its cells' formulas, which are written as LibreOffice
  writes them (`SUBTOTAL(109,$Sales.$C$2:$C$7)`).

- Formulas can refer to a range by name (`Sales[Revenue]`): see
  [Formulas](formulas.md#Formulas-that-refer-to-a-table).

## Not available

LibreOffice has no styles for database ranges: format their cells instead. `style` (and
`writetable`'s `table_style`) can only be `nothing` or `"None"`; any other style is an error.

LibreOffice has no calculated columns: a formula isn't filled into rows added to a range. Write it
into the new rows with [`setFormula`](@ref).
