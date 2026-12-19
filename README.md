# OpenDocumentSpreadsheets.jl

[![CI][ci-img]][ci-url]
[![codecov][codecov-img]][codecov-url]
[![stable][docs-stable-img]][docs-stable-url]
[![dev][docs-dev-img]][docs-dev-url]
[![License][license-img]](LICENSE)

[ci-img]: https://img.shields.io/github/actions/workflow/status/TimG1964/OpenDocumentSpreadsheets.jl/CI.yml?branch=master&event=push&style=flat-square&logo=githubactions&logoColor=white&labelColor=475569&label=CI
[ci-url]: https://github.com/TimG1964/OpenDocumentSpreadsheets.jl/actions/workflows/CI.yml?query=branch%3Amaster
[codecov-img]: https://img.shields.io/codecov/c/github/TimG1964/OpenDocumentSpreadsheets.jl/master?style=flat-square&logo=codecov&logoColor=white&labelColor=475569&label=codecov
[codecov-url]: https://codecov.io/gh/TimG1964/OpenDocumentSpreadsheets.jl
[docs-stable-img]: https://img.shields.io/badge/docs-stable-16A34A?style=flat-square&logo=gitbook&logoColor=white&labelColor=475569
[docs-stable-url]: https://TimG1964.github.io/OpenDocumentSpreadsheets.jl/stable
[docs-dev-img]: https://img.shields.io/badge/docs-dev-D97706?style=flat-square&logo=gitbook&logoColor=white&labelColor=475569
[docs-dev-url]: https://TimG1964.github.io/OpenDocumentSpreadsheets.jl/dev
[license-img]: https://img.shields.io/badge/license-MIT-0284C7?style=flat-square&logo=readme&logoColor=white&labelColor=475569


Read, write and edit OpenDocument spreadsheets (`.ods`, `.fods`, `.ots`), the format of
LibreOffice Calc, in pure Julia. No LibreOffice installation is needed, and editing a file keeps
everything you didn't change exactly as it was. Tables go straight to and from DataFrames and any
other Tables.jl source.

## Features

- **Reading and writing** `.ods`, flat `.fods` and `.ots` files: typed values, tables
  (Tables.jl), formulas, whole files or rows as they stream. An edited file keeps everything not
  changed exactly as it was, except formulas' results, which LibreOffice calculates again.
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

## Installation

```julia
using Pkg
Pkg.add("OpenDocumentSpreadsheets")
```

or, at the REPL's package prompt (press `]`), `add OpenDocumentSpreadsheets`.

## Example

```julia
using OpenDocumentSpreadsheets

# Read a sheet as a table
dt = readtable("data.ods", "Sheet1")

# Read single values
ods = readods("data.ods")
ods["Sheet1"]["B2"]

# Write a table
writetable("out.ods", "Results" => (a = [1, 2, 3], b = ["x", "y", "z"]))
```

See the [documentation](https://TimG1964.github.io/OpenDocumentSpreadsheets.jl/dev) for more.

## Coming from XLSX.jl?

The functions have XLSX.jl's names and arguments, with `ods` in place of `xlsx` (`readods`,
`openods`, `writeods`, …).
[Coming from XLSX.jl](https://TimG1964.github.io/OpenDocumentSpreadsheets.jl/dev/xlsx/) lists the
differences.

## Source Code

The source code for this package is hosted at [https://github.com/TimG1964/OpenDocumentSpreadsheets.jl](https://github.com/TimG1964/OpenDocumentSpreadsheets.jl).

## Licence

The source code for the package **OpenDocumentSpreadsheets.jl** is licensed under the [MIT License](LICENSE).

## Getting Help

If you're having any trouble, have any questions about this package
or want to ask for a new feature,
just open a new [issue](https://github.com/TimG1964/OpenDocumentSpreadsheets.jl/issues).

## Contributing

Contributions are always welcome!

To contribute, fork the project on [GitHub](https://github.com/TimG1964/OpenDocumentSpreadsheets.jl)
and send a Pull Request.

## Related Packages

* [ODSFiles.jl](https://github.com/ritulahkar/ODSFiles.jl/)

* [OdsIO.jl](https://github.com/sylvaticus/OdsIO.jl)

* [ODSDecrypt.jl](https://github.com/TimG1964/ODSDecrypt.jl): read and write password-encrypted
  `.ods` files, with OpenDocumentSpreadsheets.jl.
