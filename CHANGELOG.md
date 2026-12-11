# Changelog

## [Unreleased]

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