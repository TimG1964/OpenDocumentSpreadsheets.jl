# Changelog

## Unreleased

LibreOffice 27.2's new formulas and histogram bins can be read and written. The files still open in earlier
versions, which show what they can of them. Tested with 27.2's first release candidate and 26.8.3.

### Added

- **Formulas that spill**: `setFormula(sh, "E1:E3"; val = "=UNIQUE(A1:A9)", spill = true)`. LibreOffice 27.2
  and later show the results in as many cells as they need, and earlier versions fill the range given.
  Unlike XLSX.jl, `spill` is needed: a formula without it is an ordinary one, as before. `spill` was an
  error, even as `false`, which is now the same as leaving it out.
- **`getSpillRanges`** lists the ranges of a sheet's formulas that spill. `getFormula` gives their formula in
  every cell of the range, without braces.
- **`LAMBDA`, `MAP`, `REDUCE`, `SCAN`, `BYROW`, `BYCOL`, `MAKEARRAY`, `ISOMITTED` and `ARRAYTOTEXT`** in formulas, with
  optional parameters (`LAMBDA(x,[y],…)`) and functions given by name alone (`BYROW(A1:B4,SUM)`). They need
  LibreOffice 27.2: earlier versions show an error.
- **`A1#`** (the cells a formula's results fill) and `#SPILL!` in formulas. An `@` is left out, as LibreOffice does
  when it saves.
- **`setSeriesBinning` takes `underflow` and `overflow`**, a histogram's bins for all values up to one number and
  above another, and `getSeriesBinning` reads them. Versions before 27.2 draw the histogram without them.
- **`setFormula(sh, 2:4, 3, "=A2*2")` and `setdata!(sh, 2:4, 3, 0)`** take rows and columns as ranges, as XLSX.jl's
  do, or `:` for the used ones. Before, only `:` in `setdata!` was taken, and a range was a `MethodError`.

### Changed

- `setFormula` over a range returns the first cell's formula, as stored, as XLSX.jl's does. It returned `nothing`.
- `getChartKind` gives `:correlationCircle` for LibreOffice 27.2's correlation circles. Their titles and
  formatting can be changed, but not their series.
- Saving an edited file is faster: by about a fifth to two fifths in a table of 10,000 rows and 10 columns. What is
  saved is the same.
- Reading some of a table's columns (`readtable(file, sheet, "A:C")`) is faster, as the other columns' cells are
  no longer read: by about 30 to 40% for 3 columns in a table of 100,000 rows and 10 columns.
- Large files are written faster when Julia has more than one thread, as they are compressed on another thread:
  by about 15%, or 20 to 35% when streamed, for 100,000 rows. The files are the same.

### Fixed

- An edited file keeps what LibreOffice 27.2 saved in it: which formulas spill (they became fixed array
  formulas), and the time of a note in UTC.
- In a table, `[ID]`, `[Q1]` or `[2024]` in a formula is the table's column of that name. It was taken for a
  cell or a whole column, and a formula that doesn't work was saved. Outside a table it is now an error, as
  for any other column. `Sales[ID]` and `[@ID]` were right already.
- `setSeriesBinning` rejects an infinite `binSize` before it changes anything.
- `LET`'s names are recognised whatever their case (`LET(X,2,x+1)`), and where they are called as functions.
- Quoted text in a formula that isn't a reference, such as `'file:///a.ods'#Total`, is stored as given.

## [v0.3.0](https://github.com/TimG1964/OpenDocumentSpreadsheets.jl/tree/v0.3.0) - 2026-12-24

Charts already made can be changed, formulas can refer to tables by name, and the API is closer to
XLSX.jl v0.14.0's. Some changes may affect existing code: the ones marked **Breaking** below, that an
edited file is saved without its formulas' results, and that `setFormula` over a range shifts relative
references.

### Added

- **`gettransposedtable` and `readtransposedtable`** read a table whose variables are in rows instead of
  columns, from a sheet and from a file. They take XLSX.jl's arguments, and `readtransposedtable` an `IO`
  or a sheet's number too.
- **`setChartDispBlanksAs` and `getChartDispBlanksAs`** set and read how a chart plots empty cells, as
  XLSX.jl's do. Before, only `addChart`'s `emptyCells` set it.
- **`setFormula(sh, "B2", "=A1*2")`** takes the formula as an argument, as XLSX.jl's does, as well as
  `val`.
- **`getRowHeight(sh, 3)`, and `getColumnWidth(sh, "C")` or `getColumnWidth(sh, 3)`**, take a row or
  column on its own.
- **`getConditionalFormats(sh, "A1:B10")`** gives only the rules that apply to any of those cells, and takes
  a file and a reference with its sheet.
- **`clearFormulaValues`** removes the results saved with formulas, in a file, a sheet or some cells, and
  returns how many formulas had one. It takes XLSX.jl's arguments.
- **Formulas can refer to tables by name**, in `setFormula` and in a defined name's formula:
  `=SUM(Sales[Qty])`, `=SUM(Sales[[Qty]:[Total]])`, `=COUNTA(Sales[#All])`, and, in a cell of the
  table, `=[@Qty]*[@Price]`. They are stored as cell ranges, as LibreOffice saves them. An unknown
  table or column is an error, and so is `[@Qty]` outside a table. Before, the text was stored as
  given, and LibreOffice showed an error. `settotals!`'s custom formulas take the same references.
- **`renamecolumn!`, `resizetable!` and `addtablecolumn!`** rename a table's column, change the cells a
  table covers, and add a column at its right, with values or a formula. They take XLSX.jl's
  arguments and make its checks, except where LibreOffice allows more (a table may overlap others).
- **`getSeriesName`, `getSeriesNameRange`, `getChartSeriesCount` and `setSeriesName` work on every
  chart**, as XLSX.jl's do. Before, they worked only on histograms (`ChartEx`). `setSeriesName` takes a
  `CellRef` or `SheetCellRef` to take the name from a cell; a string is always text.
- **`setAxisScaling` takes `logBase`** (10, or `:inherit` for a linear axis), as XLSX.jl's does.
- **Charts already made can be changed**, with XLSX.jl's functions: `setSeriesRange` changes the cells a
  series plots, keeping its name and look; `deleteSeries` deletes a series, the others keeping their
  colours, formatting and legend entries; `setChartAnchor` moves or resizes a chart; `setPlotAreaFill`
  and `setChartSpaceFill` set the plot area's and the whole chart's fill; `setDataLabelPosition` sets
  where a series' or a point's labels go, refusing a position LibreOffice would replace for that kind of
  chart, and `getDataLabelPosition` takes a series and a point. `setChartAnchor` moves a chart anchored
  to the page, as a chart sheet's is, onto cells; a flat file's (`.fods`) own charts can't be moved.
- **`refreshChartData`** writes the copy of a chart's data LibreOffice keeps in the chart (its local
  table) from the cells now, for a chart, a sheet or a file, as LibreOffice writes it. Programs that
  show a chart without its cells, and LibreOffice for a chart copied out of the spreadsheet, draw from
  it: a chart made here had none, and a file's own charts kept an old one. Histograms, whose bins
  LibreOffice works out, are skipped.
- **On a pie or doughnut chart, `setLegendEntryDeleted` and `getLegendEntryDeleted` work on its points**,
  whose entries its legend shows, as XLSX.jl's do. Before, they took series, and a pie has one.
- **`setSeriesExplosion` takes `:inherit`**, which removes the setting, and goes up to 400 percent, as
  XLSX.jl's does. Before, it stopped at 100, though LibreOffice draws more.
- **`deleteChart` deletes a file's own chart anchored to the page.** Before, that was an error.

### Changed

- **Breaking: `getRowHeight` of a row the sheet doesn't have is `nothing`**, as for a row with no height
  set. Before, it was `-1`.
- **Breaking: chart settings that are one of a fixed list of words read back as a `Symbol`**, as they
  are set, and as XLSX.jl's do. Before, they were a `String`. **Code such as `line.dash == "solid"`
  now gives `false`, with no error.** The fields are `DrawingLine`'s `dash`, `cap`, `compound` and
  `join`; `DrawingRunProps`' `under`, `strike` and `caps` (so `getLabelTextProp` too);
  `DrawingParaProps`' `align`; `DrawingBodyProps`' `vertical`, `wrap`, `anchor`, `vertoverflow` and
  `horzoverflow`; and `DrawingShapeProps`' `bwmode`. The keyword constructors take either.
  A `DrawingFill`'s `preset` stays a `String`, unlike XLSX.jl's: in a LibreOffice file it is a name
  anyone can give, such as `"Black 45 Degrees"`.
- **Breaking: a dash made here reads back as the name `setSeriesLine` took**: `dash = :sysDot` reads
  back as `:sysDot`. Before, it was the name in the file, `"odsfDashSysDot"`. Another file's dash
  reads as its name in the file, as a `Symbol`.
- **Breaking: error bars read back with the words that set them.** A `ChartErrorBars`' `value_type`
  is `:fixed`, `:percent`, `:stdDev`, `:stdErr` or `:range`, as `setSeriesErrorBars` takes, and its
  `direction` and `bar_type` are `:x`/`:y` and `:both`/`:plus`/`:minus`. Before, they were the
  strings `"fixedVal"`, `"percentage"`, `"stdDev"`, `"stdErr"`, `"cust"`, `"x"`, `"both"` and so on.
- **The charts API page says which parts stay the same between versions**: the names and arguments
  of the functions, the names of the types, the fields their docstrings describe, and their keyword
  constructors. Not the `raw` fields, a `FormatSite`'s `container` and `props`, or building a type
  from all its fields.
- `getDataLabelPosition` takes `pareto`, as XLSX.jl's does; `pareto = true` is an error, as
  LibreOffice has no Pareto charts. `DrawingBodyProps` has a keyword constructor for every field.
- **Trendlines and error bars are refused where LibreOffice doesn't draw them, or draws them wrong**,
  with an `ODSError` naming the kind of chart. `addSeriesTrendline` works on column, bar, line, area
  and scatter charts that aren't stacked or 3-D, and on histograms (on a stacked chart LibreOffice drew the line from
  the series' own values, not where it is drawn); `setSeriesErrorBars` on the same charts stacked or
  not, but not percent-stacked, and `direction = :x` only on a scatter chart. Before, they were stored
  on any chart: LibreOffice drew nothing on a pie, doughnut, radar, bubble or 3-D chart, and didn't
  save a stock chart with error bars at all.
- **They refuse arguments that don't apply, as XLSX.jl's do**: `order` except on `:poly`, `period`
  except on `:movingAvg`, `intercept` except on `:linear`, `:exp` and `:poly`, anything but `period`
  and `name` on a moving average (LibreOffice drew it as a straight line), a `period` not less than
  the number of points (it drew nothing), a negative `forward`, `backward` or error bar `value` (it
  drew them as positive), and `plus` or `minus` except with `type = :range`.
- **A new trendline is a dotted line in its series' colour, 1.5 points wide**, as XLSX.jl's are.
  Before, it was LibreOffice's thin black line.
- **`setSeriesExplosion` without `point` clears the points' own settings**, so every slice moves, as
  in XLSX.jl. Before, slices set one by one kept their own.
- **A chart's handle gives where the chart is now.** `c.sheet`, `c.from` and `c.to` are found again
  each time, as XLSX.jl's are. Before, they kept the values from when the handle was made: after the
  sheet was renamed, `addSeries(c, "C1:C5")`, `setSeriesName` and error bars from cells referred to
  the old name, and the chart showed nothing, with no error.
- **A chart function given the wrong type of chart is an `ODSError`** that says so and, where there is
  one, names the function to use instead (`getLabelPosition` on a `Chart`: use `getDataLabelPosition`).
  Before, it was a `MethodError`. `setSeriesSubtotals` and the other functions for chart kinds
  LibreOffice doesn't have give their own error on every chart.
- **A logarithmic axis can't have a bound of 0 or less**: `setAxisScaling`, `setAxisMin`,
  `setAxisMax` and `setAxisLogBase` refuse one, as XLSX.jl's do. Before, the bound was stored, and
  LibreOffice ignored it. A date axis can't be made logarithmic.
- **A new series' colour is one no other series has.** Without `color`, `addSeries` gives a series
  LibreOffice's colour for its place, as before, unless another series already has it; then the first
  of LibreOffice's colours not in use. Before, two series could have the same colour.
- **An edited file is saved without the results of its formulas**, so that LibreOffice calculates them when
  it opens it. Before, it showed many of the old results (those of text, dates, percentages and
  `TRUE`/`FALSE`, and in any cell with formatting), though a cell they use had changed. This happens once
  a value, a formula, a defined name, or the rows, columns or sheets change. **The formulas then read as
  `missing` in the saved file** until a spreadsheet program has saved it. `writeods` and `saveods` take
  `keep_results=true` to save the old results as before.
- **`setFormula` over a range shifts relative references from cell to cell**, as XLSX.jl's does and
  as LibreOffice fills a range: `setFormula(sh, "D2:D4"; val = "=A2*2")` gives `=A2*2`, `=A3*2` and
  `=A4*2`. Before, every cell got `=A2*2`. Write `=A$2*2` for a reference that stays.
- **Inserting rows or columns inside a pivot table or just after it, and deleting any of one, are
  errors**, as in LibreOffice, and leave the file unchanged. Before, the edit was made, and left the
  pivot table damaged.

### Deprecated

- **`getLabelPosition`**: use `getDataLabelPosition`, which does the same on every chart.
- **`getChartLegend`**, which gives the file's XML: use `getLegendPos`, `getLegendOverlay`,
  `getLegendShapeProps` and `getLegendTextProps`.

Both still work, with a warning when Julia is started with `--depwarn=yes`, and will be removed.

### Fixed

- **A large integer reads back exactly, until the file is closed.** `typemax(Int64)` was an error,
  and `2^53 + 1` read as `2^53`. In a saved file, LibreOffice still holds numbers as `Float64`.
- **Writing an integer too large for an `Int64` is an error that says so.** Before, it was an
  `InexactError`.
- **An XY or bubble series without x values of its own takes the first series'**, as LibreOffice reads
  it. It took the series before's, so the third series of a scatter chart LibreOffice saved could read
  the second's x values. Deleting the first series, or changing its x values, gives the series sharing
  them their own copy.
- **A series named by a cell holding a number has the number's name as LibreOffice shows it**: `3`,
  not `3.0`.
- **A pie or doughnut chart made here keeps its categories.** `addSeries(c, …; categories)` lost them,
  so the legend and labels showed 1, 2, 3…, and `getChartSeries` gave none. New pies have the axes
  LibreOffice's own have, which hold the categories, and their slices now go clockwise, as in
  LibreOffice.
- `settotals!` and `appendtable!` no longer write over a formula below the table that has not been
  calculated yet: it counted as an empty cell.
- A pivot table's buttons follow it when it moves or its sheet is renamed, and a pivot table goes
  with its sheet when the sheet is deleted, as in LibreOffice.

## [v0.2.1](https://github.com/TimG1964/OpenDocumentSpreadsheets.jl/tree/v0.2.1) - 2026-12-16

### Added

- **`writetable` takes `anchor_cell` when writing several sheets**
  ([#18](https://github.com/TimG1964/OpenDocumentSpreadsheets.jl/issues/18)). Give one cell to start
  every table there (`writetable("report.ods", "A" => t1, "B" => t2; anchor_cell = "A3")`), or a
  vector or tuple with one cell per sheet. This works for `"Sheet" => table` pairs, a vector of
  `(sheetname, data, columnnames)` tuples, and the keyword form. Before, the pair form refused
  the keyword, and the others placed only the first table at `anchor_cell` and the rest at A1.
  With `streaming=true`, every anchor must still be A1. XLSX.jl gets the same change.
- `readtable`, `readto`, `gettable` and `eachtablerow` take a `CellRange` object, as well as its
  string, for a table's cell range, as XLSX.jl's do.
- **Password-encrypted files are recognised.** Opening one is an error that says the file is
  encrypted and suggests [ODSDecrypt.jl](https://github.com/TimG1964/ODSDecrypt.jl), as XLSX.jl
  suggests XLSXDecrypt.jl. Before, such a file failed with an error about its missing
  `content.xml` or its XML. Both of LibreOffice's schemes are recognised: ODF 1.2 encryption, and
  the whole-package encryption of LibreOffice 24.2 and later. The docs (Supported features,
  Tutorial, Protecting sheets, Coming from XLSX.jl) show how to read and write these files with
  ODSDecrypt.jl.
- The README's *Alternative Packages* is renamed *Related Packages*, and also links ODSDecrypt.jl.
  The docs' home page gets the same section, as XLSX.jl's has.

### Fixed

- **Number formats with a padding `_c` show correctly in LibreOffice.** A padding is written as
  the spaces LibreOffice gives the width of `c` (two for `_0`, one for `_)`), as LibreOffice
  writes it. It was always one space, and LibreOffice reads the code back from those spaces, so
  `#,##0_0` showed a stray `"` or `_0` in LibreOffice Calc.
- A padding in LibreOffice's own forms reads back with the text around it: `-_-` and `_-£` in
  one text (they read as `_-`), and several paddings in a row, such as `_0_0`.

## [v0.2.0](https://github.com/TimG1964/OpenDocumentSpreadsheets.jl/tree/v0.2.0) - 2026-12-12

Preparing the shared core (`SheetCore`) for use by XLSX.jl too. Where the two packages
differed on the core's types, the core now behaves as XLSX.jl does (sorting references by
position is kept), so that XLSX.jl's users see as little change as possible when it adopts the
core.

### Added

- **A table can be read from a cell range.** `readtable`, `gettable` and `eachtablerow` accept a
  cell range such as `"A6:F21"` where they take columns, and read only its rows: the first is the
  header (with `header=true`), the last is the last row read. This reads one of several tables
  on a sheet ([#14](https://github.com/TimG1964/OpenDocumentSpreadsheets.jl/issues/14)).

### Changed

- **Errors show as `SpreadsheetError`.** `ODSError` is still the type to catch (`e isa
  ODSError`, `@test_throws ODSError` work as before), but it prints as `SpreadsheetError: …`, a
  name it will share with XLSX.jl's `XLSXError`.
- **Column letters are read in either case**, as in XLSX.jl: `row["b"]` is column B (it was an
  error).
- **A single row past the last** given where a row range is expected (`"1048577"`) is an error
  that says so, as in XLSX.jl, rather than an invalid reference.
- `collect` on a table row gives a `Vector` of the cell value types (`eltype` of a `TableRow`
  is no longer `Any`), and so does `getdata(row, cols)` for several columns (it was a
  `Vector{Any}`).

### Fixed

- A cell range given as a table's columns (`readtable(file, sheet, "A6:F21")`) kept its columns
  and ignored its rows, so it read the first table on the sheet without a warning
  ([#14](https://github.com/TimG1964/OpenDocumentSpreadsheets.jl/issues/14)).
- The docs say when to use `readdata` (the cells as they are, a header row included) and when
  `readtable` (column names from the header, a type for each column): in their docstrings, the
  Tutorial and the Cookbook ([#15](https://github.com/TimG1964/OpenDocumentSpreadsheets.jl/issues/15)).
- A quoted sheet name containing a comma (`'Q1, Q2'!B2,'Q1, Q2'!B4`) is read as one name in an
  Excel-style list of ranges.
- `length` of a whole sheet's range no longer overflows on 32-bit Julia.
- In Excel's display rules, a date after 9999-12-31 shows as `###########`, and a fraction's
  whole part past 10¹⁸ no longer throws.

## [v0.1.1](https://github.com/TimG1964/OpenDocumentSpreadsheets.jl/tree/v0.1.1) - 2026-12-11

- No changes to the package itself.
- The installation instructions now add the package from the General registry
  (`Pkg.add("OpenDocumentSpreadsheets")`).

## [v0.1.0](https://github.com/TimG1964/OpenDocumentSpreadsheets.jl/tree/v0.1.0) - 2026-12-06

Initial release.

Read, write and edit OpenDocument spreadsheets (`.ods`, `.fods`, `.ots`), the format of
LibreOffice Calc, in pure Julia. No LibreOffice installation is needed, and editing a file keeps
everything you didn't change exactly as it was. Tables go straight to and from DataFrames and any
other Tables.jl source.

### Features

- **Reading and writing** `.ods`, flat `.fods` and `.ots` files: typed values, tables
  (Tables.jl), formulas, whole files or rows as they stream. An edited file keeps everything not
  changed exactly as it was.
- **Formatting:** fonts, fills, borders, alignment, number formats, named styles, merges,
  widths, heights, and conditional formats.
- **Sheets and settings:**
  - row and column inserts and deletes, with references following;
  - sheet operations, named ranges, hiding, grouping, panes, protection, printing and document
    properties.
- **Objects:** hyperlinks, notes and threaded comments, pictures, validity rules, database ranges
  and AutoFilters.
- **Charts and sparklines:** create, read and format LibreOffice's charts (22 kinds, stock charts,
  histograms and chart sheets) and sparklines.

Everything is stored as LibreOffice stores it, and behaves as it does in LibreOffice Calc. The
package is tested against LibreOffice. OpenDocument files from other programs are read by the
standard; the documentation's
[Supported features](https://TimG1964.github.io/OpenDocumentSpreadsheets.jl/stable/features/#Files-from-other-programs)
page says what that covers.