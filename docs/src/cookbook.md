```@meta
CurrentModule = OpenDocumentSpreadsheets
```

# Cookbook

Short answers to common questions, each with the code to do it. Every recipe links to the guide
page that covers the topic in full.

The recipes run in order: most use the `sales` DataFrame from the first recipe, and the `sales.ods`
and `report.ods` files written by the first two. They need these packages (DataFrames is installed
with `Pkg.add("DataFrames")`):

```julia
using OpenDocumentSpreadsheets, DataFrames, Dates
```

## Reading and writing data

### How do I write a DataFrame to a new file?

```julia
sales = DataFrame(region = ["North", "South", "East", "West"], revenue = [1000, 1500, 900, 1200])
writetable("sales.ods", sales; sheetname = "Sales", overwrite = true)
```

The column names become the header row. `overwrite = true` replaces the file if it exists. Any other
Tables.jl table works the same way, such as a named tuple of columns. See
[Creating and editing files](tutorial/creatingFiles.md).

### How do I write several DataFrames to separate sheets?

Give each sheet's name and its table as a pair:

```julia
costs = DataFrame(item = ["Rent", "Staff", "Travel"], amount = [400, 2500, 320])
writetable("report.ods", "Sales" => sales, "Costs" => costs; overwrite = true)
```

### How do I read a sheet into a DataFrame?

```julia
df = DataFrame(readtable("report.ods", "Costs"))
```

The header row gives the column names, and each column gets the narrowest type of its values. To
read only some columns, or a table that starts lower down, give its columns and its first row:

```julia
df = DataFrame(readtable("report.ods", "Sales", "A:B"; first_row = 1))
```

`missing_strings = ["NA"]` reads such cells as `missing`; empty cells are `missing` already. See the
Tutorial's [Reading a table](tutorial/tutorial.md#Reading-a-table).

### How do I read one of several tables on a sheet?

Give the table's cell range, with its header row first. Here a sheet holds two tables, one under
the other with an empty row between them:

```julia
ods = newods("Summary")
s = ods["Summary"]
writetable!(s, (team = ["North", "South"], score = [140, 160]); anchor_cell = "A1")   # rows 1 to 3
writetable!(s, (name = ["Ann", "Bo", "Cy"], points = [13, 16, 4]); anchor_cell = "A5")  # rows 5 to 8
writeods("results.ods", ods; overwrite = true)

teams   = DataFrame(readtable("results.ods", "Summary", "A1:B3"))   # 2 rows: team, score
players = DataFrame(readtable("results.ods", "Summary", "A5:B8"))   # 3 rows: name, points
```

Only the rows in the range are read. Use [`readdata`](@ref) when you want the cells as they are, in a
`Matrix{Any}` with the header as its first row.

### How do I write a DataFrame into an existing file, below other cells?

```julia
openods("report.ods"; mode = "rw") do ods
    s = addsheet!(ods, "Summary")
    s["A1"] = "Costs, 2025"
    writetable!(s, costs; anchor_cell = "A3")      # the header in row 3, the rows below it
end
```

The file is saved when the block ends. [`writetable!`](@ref) writes into any sheet, with its
top-left cell at `anchor_cell`.

### How do I read a cell or a range?

```julia
readdata("report.ods", "Sales.B2:B5")       # a 4×1 matrix: 1000, 1500, 900, 1200

ods = readods("report.ods")
ods["Sales"]["A2"]                          # "North"
```

A reference names its sheet with a dot, as LibreOffice writes it: `Sales.B2`. See
[Addressing cells and ranges](concepts/addressing.md).

### How do I add a sheet to an existing file?

```julia
openods("report.ods"; mode = "rw") do ods
    notes = addsheet!(ods, "Notes")
    notes["A1"] = "Figures are provisional."
end
```

The file is saved when the block ends. See [Managing sheets](sheets/sheets.md).

### How do I name a range and read it by its name?

```julia
openods("report.ods"; mode = "rw") do ods
    addDefinedName(ods, "Revenue", "Sales.B2:B5")    # Sheet ▸ Named Ranges and Expressions
end

revenue = vec(readods("report.ods")["Revenue"])
```

Indexing a file with a name gives the cells it refers to as a matrix; `vec` makes it a vector. The
name can be used in formulas too: `=SUM(Revenue)`. See [Named ranges](data/namedRanges.md).

### How do I add a formula?

```julia
openods("report.ods"; mode = "rw") do ods
    s = ods["Sales"]
    s["A6"] = "Total"
    setFormula(s, "B6"; val = "=SUM(B2:B5)")
    s["C1"] = "Share"
    setFormula(s, "C2:C5"; val = "=B2:B5/B6", array = true)   # one array formula over C2:C5
end
```

`array = true` enters the formula over the whole range at once, as Ctrl+Shift+Enter does. The
formulas have no values until LibreOffice opens the file and calculates them. See
[Formulas](data/formulas.md).

## Formatting

### How do I format a header row?

Make a **cell style** for it, and give the header that style. The style is listed in LibreOffice's
Styles deck, and changing it there changes every cell that uses it:

```julia
ods = openods("sales.ods"; mode = "rw")
s = ods["Sales"]
addCellStyle(ods, "Header"; font = (bold = true, color = "FFFFFF"),
             fill = (pattern = "solid", fgColor = "4472C4"),
             border = (bottom = ["style" => "medium", "color" => "000000"],))
setCellStyle(s, "A1:B1", "Header")
setBorder(s, "A1:B5"; outside = ["style" => "thin", "color" => "000000"])   # a box round the table
setColumnWidth(s, "A:B"; width = 14)
writeods("sales_formatted.ods", ods)
```

```@raw html
<!-- shot: cookbook_header file=sales_formatted.ods cells=4x7 -->
```
![The Sales sheet with a bold white header on a blue fill, a line under the header and a box round the table](images/cookbook_header.png)

`setFont`, `setFill`, `setBorder` and `setAlignment` format cells directly, as Format ▸ Cells does.
See [Cell formats](formatting/cellFormatting.md).

### How do I show numbers as currency, percentages or dates?

```julia
ods = newods("Formats")
s = ods["Formats"]
s["A1:A4"] = ["Price"; "Share"; "Date"; "Count";;]
s["B1:B4"] = Any[1234.5; 0.256; Date(2025, 3, 9); 9876543;;]
setFormat(s, "B1"; format = "Currency")
setFormat(s, "B2"; format = "0.0%")
setFormat(s, "B3"; format = "D MMMM YYYY")
setFormat(s, "B4"; format = "#,##0")
setColumnWidth(s, "A:B"; width = 16)
writeods("formats.ods", ods)
```

```@raw html
<!-- shot: cookbook_formats file=formats.ods cells=3x5 -->
```
![Four values shown as 1,234.50 dollars (the currency of the computer that opened the file), 25.6%, 9 March 2025 and 9,876,543](images/cookbook_formats.png)

The value in each cell is unchanged; only how it is shown. A format code is written as in Format ▸
Cells ▸ Numbers ▸ Format code, and `"Currency"` uses the currency of whoever opens the file. See
[Number formats](@ref).

### How do I highlight values above a threshold?

A conditional format, which LibreOffice applies again whenever the values change. Here it gives the
cells LibreOffice's built-in *Good* style:

```julia
ods = openods("sales.ods"; mode = "rw")
setConditionalFormat(ods["Sales"], "B2:B5", :cellIs; operator = "greaterThan", value = "1100",
                     style = "Good")
writeods("sales_highlight.ods", ods)
```

```@raw html
<!-- shot: cookbook_highlight file=sales_highlight.ods cells=3x6 -->
```
![The revenue column with 1500 and 1200, the values over 1100, in green on a light green fill: the Good style](images/cookbook_highlight.png)

See [Conditional formats](formatting/conditionalFormatting.md) for data bars, colour scales, icon
sets and the other conditions.

### How do I set column widths?

```julia
openods("report.ods"; mode = "rw") do ods
    setColumnWidth(ods["Costs"], "A"; width = 20)   # in characters of the default font
    autofitColumns(ods["Sales"], "A:C")             # LibreOffice's optimal width
end
```

See [Column width and row height](layout/widthAndHeight.md).

## LibreOffice features

### How do I make a database range with a totals row?

A database range (Data ▸ Define Range) is a named block of rows under a header row, with filter
buttons. `writetable` makes one as it writes a DataFrame:

```julia
writetable("sales_table.ods", sales; sheetname = "Sales", as_table = true, table_name = "Sales",
           totals = ["region" => "Total", "revenue" => :sum], freeze_header = true)
```

```@raw html
<!-- shot: cookbook_table file=sales_table.ods cells=3x7 top=keep -->
```
![The sales data as a database range with filter buttons on its region and revenue headers, and a totals row reading Total and 4600](images/cookbook_table.png)

The totals row, A6:B6, holds `Total` and a formula summing the revenue. To make a database range of
cells already in a sheet, use [`addtable!`](@ref) and [`settotals!`](@ref). Database ranges have no
styles of their own: format one with cell styles. See [Database ranges](data/tables.md).

### How do I make a chart?

```julia
using OpenDocumentSpreadsheets.Charts

ods = openods("sales.ods"; mode = "rw")
addChart(ods["Sales"], :column; anchor = "D2:K17", data = "A1:B5", title = "Revenue by region",
         firstRowLabels = true, firstColumnLabels = true)
writeods("sales_chart.ods", ods)
```

```@raw html
<!-- shot: cookbook_chart file=sales_chart.ods cells=12x18 zoom=80 -->
```
![A column chart titled Revenue by region, with one column for each of North, South, East and West, beside the data](images/cookbook_chart.png)

`data` is the whole range, as LibreOffice's chart wizard takes it, with the first row and column as
labels. LibreOffice draws the chart from the cells, so it follows them when they change. See
[Creating charts](charts/creating.md).

### How do I put a small chart in a cell?

A sparkline: a line or column chart of a row or column of values, drawn inside one cell.

```julia
ods = newods("Trend")
s = ods["Trend"]
s["A1:F1"] = ["Region" "Q1" "Q2" "Q3" "Q4" "Trend"]
s["A2:E3"] = ["North" 10 14 12 18; "South" 20 17 15 11]
addSparklines(s, "F2:F3", "B2:E3")      # one per row
writeods("trend.ods", ods)
```

See [Sparklines](charts/sparklines.md).

### How do I make a drop-down list?

```julia
openods("sales.ods"; mode = "rw") do ods
    s = ods["Sales"]
    s["C1"] = "Status"
    addDataValidation(s, "C2:C5"; type = :list, values = ["Open", "Closed", "On hold"])
end
```

This is Data ▸ Validity, with *List* allowed. For a longer list, put the items in cells and give
their range as `formula1`. See [Validity](data/validity.md).

### How do I freeze the header row?

```julia
openods("sales.ods"; mode = "rw") do ods
    freezePanes(ods["Sales"]; nrows = 1)    # row 1 stays in view as the sheet scrolls
end
```

This is View ▸ Freeze Cells ▸ Freeze First Row. See
[Panes, the view and tab colours](layout/panesAndView.md).

### How do I group detail rows so they can be collapsed?

```julia
ods = newods("Budget")
s = ods["Budget"]
s["A1:A7"] = ["Item"; "Rent"; "Rates"; "Premises total"; "Salaries"; "Pensions"; "Staff total";;]
s["B1:B7"] = Any["Cost"; 400; 120; 520; 2500; 300; 2800;;]
groupRows(s, 2:3)                        # shown, with a button beside them
groupRows(s, 5:6; collapsed = true)      # hidden, with a button to show them
writeods("budget_grouped.ods", ods)
```

This is Data ▸ Group and Outline ▸ Group. See [Hiding and grouping](layout/hideAndGroup.md).

### How do I insert a picture or logo?

```julia
openods("report.ods"; mode = "rw") do ods
    addImage(ods["Notes"], "D2", "logo.png"; alt = "The company logo")  # PNG, JPEG or GIF
end
```

The picture is placed at its own size, anchored to D2. See [Pictures](objects/pictures.md),
including how to insert a plot made in Julia.

### How do I link to another sheet?

```julia
openods("report.ods"; mode = "rw") do ods
    addHyperlink(ods["Notes"], "A3"; location = "Costs.A1", display = "See the costs")
end
```

```@raw html
<!-- shot: cookbook_links file=report.ods sheet=Notes cells=8x10 -->
```
![The Notes sheet after this recipe and the last: the text in A1, a blue underlined link in A3, and the picture, here a colour gradient, placed at D2](images/cookbook_links.png)

A `url` links to a web page instead. See [Hyperlinks](objects/hyperlinks.md).

### How do I add a comment to a cell?

```julia
openods("report.ods"; mode = "rw") do ods
    addComment(ods["Costs"], "B3", "Includes overtime"; author = "Finance")
end
```

This is Insert ▸ Comment. `visible = true` shows the comment always, not only when the pointer is on
the cell. See [Notes and comments](objects/notes.md).

## Sheets, protection, printing and saving

### How do I make a copy of a sheet for each region?

```julia
ods = newods("Template")
template = ods["Template"]
template["A1"] = "Region:"
for region in ["North", "South", "East"]
    sheet = copysheet!(template, region)
    sheet["B1"] = region
end
setSheetVisibility(template, :hidden)
setTabColor(ods["North"], "4472C4")
writeods("regions.ods", ods)
```

See [Managing sheets](sheets/sheets.md).

### How do I protect a sheet but leave some cells editable?

```julia
ods = newods("Form")
s = ods["Form"]
s["A1:A3"] = ["Name"; "Email"; "Phone";;]
setCellProtection(s, "B1:B3"; locked = false)    # the cells to fill in
protectSheet(s; password = "secret")
writeods("form.ods", ods)
```

This is Tools ▸ Protect Sheet. Sheet protection prevents mistakes; it is not security. See
[Protecting sheets](sheets/protection.md).

### How do I set a sheet up for printing?

```julia
openods("report.ods"; mode = "rw") do ods
    s = ods["Sales"]
    setPageSetup(s; orientation = :landscape, paperSize = :A4, fitToWidth = 1, fitToHeight = 0)
    setPrintTitles(s; rows = 1)        # the header row on every page
end
```

These are Format ▸ Page Style and Format ▸ Print Ranges. See
[Page setup and printing](sheets/printing.md).

### How do I save a template or a flat file?

The file's extension says what is written:

```julia
writeods("form.ots", readods("form.ods"))   # a template: LibreOffice opens each use as a new document
writeods("sales.fods", readods("sales.ods"); overwrite = true)   # flat XML: one file, no zip
```

A flat file is easy to read and compare, so git can show what changed in it. It holds everything
the `.ods` did, its pictures and charts included, as LibreOffice's Save As ▸ Flat XML ODF
Spreadsheet writes it, and saves back to `.ods` the same way. See
[Saving and large files](saving.md).

### How do I write a file too large to hold in memory?

A large DataFrame is written row by row, without building the file in memory first:

```julia
big = DataFrame(n = 1:1_000_000, square = (1:1_000_000) .^ 2)
writetable("big_df.ods", big; sheetname = "data", streaming = true, overwrite = true)
```

Rows that are made one at a time are written as they come:

```julia
streamods("big.ods"; overwrite = true) do s
    sh = addsheet!(s, "data"; columns = ["n", "square"])
    for n in 1:1_000_000
        writerow!(sh, (n, n^2))
    end
end
```

See [Large files](saving.md#Large-files).

## Not here

- **Longer tasks**, done from start to finish, are on the [Examples](examples.md) page.
- **Pivot tables** (Insert ▸ Pivot Table) can't be made or read. Those in a file
  are kept, and move with [inserted and deleted rows and columns](layout/insertDelete.md#Pivot-tables).
- **Table styles:** LibreOffice doesn't save them in OpenDocument files; format tables with cell styles, as
  above.
