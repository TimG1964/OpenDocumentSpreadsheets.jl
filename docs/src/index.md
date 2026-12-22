```@meta
CurrentModule = OpenDocumentSpreadsheets
```

# OpenDocumentSpreadsheets.jl

Read and write OpenDocument spreadsheets (`.ods`, `.fods`, `.ots`) in pure Julia.

OpenDocument (ISO/IEC 26300) is the spreadsheet format of LibreOffice and of the public bodies that
standardise on open formats. OpenDocumentSpreadsheets reads and writes it directly: no Python, no
LibreOffice and no other program is needed.

- **Files look as LibreOffice makes them.** What it writes is what LibreOffice writes, so a file made
  here opens in LibreOffice Calc looking as it would had you made it there.
- **Editing keeps the rest of a file.** Open a file made in LibreOffice, change some cells, and save:
  everything you didn't change (styles, charts, pictures, notes, settings) stays exactly as it was.
  Formulas' results are left for LibreOffice to calculate again.
- **Tables go straight to and from Julia.** A sheet reads into a DataFrame, or any Tables.jl sink,
  and a table writes to a sheet.

It is tested against LibreOffice Calc. Spreadsheets saved as OpenDocument by other programs, such
as Apache OpenOffice, Microsoft Excel or Google Sheets, are read by the standard:
[Files from other programs](@ref) says what that covers.

![A sheet written by OpenDocumentSpreadsheets, open in LibreOffice Calc: monthly costs in columns A to C, a small line chart of the year in A15, and a column chart titled Costs by month](images/tutorial_chart.png)

## Installation

```julia
using Pkg
Pkg.add("OpenDocumentSpreadsheets")
```

or, at the REPL's package prompt (press `]`), `add OpenDocumentSpreadsheets`.

OpenDocumentSpreadsheets supports Julia 1.10 and later.

## A first look

The [Tutorial](tutorial/tutorial.md) makes this `budget.ods` in its first step.

```julia
using OpenDocumentSpreadsheets

ods = readods("budget.ods")       # open a file
sheetnames(ods)                   # ["Income", "Costs"]
sh = ods["Costs"]
sh["B3"]                          # one value
sh["A1:C10"]                      # a matrix of values

dt = readtable("budget.ods", "Costs")   # a table, for DataFrames or any Tables.jl sink

writetable("costs.ods", dt; sheetname = "Costs", overwrite = true)   # write it to a new file
```

## Where to go next

- [Getting started](tutorial/tutorial.md) walks through reading, writing and editing a file.
- The [Cookbook](cookbook.md) answers common questions, such as how to freeze the header row, in a
  few lines each.
- [Supported features](features.md) lists what the package does.
- The guide's sections cover data, formatting, layout, sheets, pictures and notes, and charts, each
  with pictures of the result in LibreOffice.
- [Examples](examples.md) works through seven complete tasks, from a summary made with formulas to
  a diverging bar chart.
- The [API reference](api.md) documents every function.
- Moving code from [XLSX.jl](https://github.com/JuliaData/XLSX.jl)? Its functions are here with the
  same names and arguments, and [Coming from XLSX.jl](@ref) lists the differences.

## Related Packages

* [ODSFiles.jl](https://github.com/ritulahkar/ODSFiles.jl/)

* [OdsIO.jl](https://github.com/sylvaticus/OdsIO.jl)

* [ODSDecrypt.jl](https://github.com/TimG1964/ODSDecrypt.jl): read and write password-encrypted
  `.ods` files, with OpenDocumentSpreadsheets.jl.
