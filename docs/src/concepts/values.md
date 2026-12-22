```@meta
CurrentModule = OpenDocumentSpreadsheets
```

# Values and types

An OpenDocument cell stores its value with a type. OpenDocumentSpreadsheets reads it as follows:

| Cell | Julia value |
|---|---|
| number, percentage, currency | `Int64` if the value is whole and its number format shows no decimals, else `Float64` |
| date | `Date`, or `DateTime` if it has a time or its format shows one |
| time (a duration) | `Dates.Time` from 0 to under 24 hours; otherwise a `Dates.CompoundPeriod` such as `1 day, 12 hours` |
| boolean | `Bool` |
| text | `String` (several paragraphs are joined with `"\n"`) |
| empty, empty text, error | `missing` |

Percentages are read as their value (50% reads as `0.5`). The currency of a currency cell is in its
[`Cell`](@ref) (`getcell(sheet, "B2").currency`).

## Writing values

Writing takes numbers, strings, `Bool`, `Date`, `DateTime`, `Time`, periods (durations), and
`missing` or `nothing` (an empty cell). Whole numbers keep their type (`7` reads back as `7`, `7.0`
as `7.0`), and floats are written exactly.

```julia
using Dates

ods = newods("Types")
types = ods["Types"]
types["A1:A8"] = ["Integer", "Float", "Text", "Boolean", "Date", "Date and time", "Time", "Duration"]
types["B1"] = 42
types["B2"] = 3.14159
types["B3"] = "Hello"
types["B4"] = true
types["B5"] = Date(2026, 11, 18)
types["B6"] = DateTime(2026, 11, 18, 13, 45)
types["B7"] = Time(9, 30)
types["B8"] = Hour(36)
setColumnWidth(types, "A:B"; width = 18)
```

```@raw html
<!-- shot: values_types cells=3x9 -->
```
![A sheet listing a value of each type: 42, 3.14159, Hello, TRUE, 2026-11-18, 2026-11-18 13:45:00, 09:30:00 and 36:00:00](../images/values_types.png)

Dates, times and booleans need a number format, or LibreOffice treats them as plain numbers the next
time it saves. OpenDocumentSpreadsheets gives them ISO formats (`2026-11-18`, `2026-11-18 13:45:00`,
`[HH]:MM:SS`, `TRUE`). A cell whose existing format fits the new value keeps it.

## Errors

A formula whose result is an error reads as `missing`. [`iserror`](@ref) and [`geterror`](@ref) tell
the two apart, with the text LibreOffice shows. A formula written by OpenDocumentSpreadsheets has no
result until LibreOffice calculates it, so take a file LibreOffice has saved, whose sheet `sh` has
`=1/0` in C2:

```julia
iserror(sh, "C2")      # true
geterror(sh, "C2")     # "#DIV/0!", or a code such as "Err:502"
```

A formula's value is the result last saved with it. After a change to the cells it uses, it may be [out
of date](../data/formulas.md#Results-that-go-out-of-date).

## Cells

[`getcell`](@ref) gives the whole cell: its value type, value, formula, style name, currency, error
text and merge spans. It is public but not exported, so import it by name:

```julia
using OpenDocumentSpreadsheets: getcell

c = getcell(types, "B2")   # 3.14159, on the Types sheet above
c.datatype     # :float, :percentage, :currency, :date, :time, :boolean, :string, :error, :empty
c.value
c.style        # the name of its cell style
```

Where a sheet holds nothing, `getcell` returns an [`EmptyCell`](@ref).

## Rich text

A text cell can hold runs of differently formatted text, as LibreOffice makes when part of a cell's
text is selected and formatted:

```julia
using OpenDocumentSpreadsheets: getRichTextString

rt = RichTextString(RichTextRun("Water is H"), RichTextRun("2", [:vertAlign => "subscript"]),
                    RichTextRun("O, and "), RichTextRun("bold", [:bold => true, :color => "red"]))
types["A10"] = rt
getRichTextString(types, "A10") == rt        # true
types["A10"]                                 # "Water is H2O, and bold", its text
```

```@raw html
<!-- shot: values_richtext cells=3x10 -->
```
![The same sheet with a cell in row 10 reading Water is H2O, and bold, with the 2 as a subscript and the word bold in bold red](../images/values_richtext.png)

A run's attributes are `:bold`, `:italic`, `:under`, `:underColor`, `:strike`, `:vertAlign`
(`"superscript"` or `"subscript"`), `:color`, `:size` and `:name`. `:under` is `true` for a single
underline, or one of LibreOffice's underlines by name (`"double"`, `"dotted"`, `"dash"`, `"wavy"`,
`"wavyDbl"`, their heavy forms and more: see [`RichTextRun`](@ref)), and `:underColor` colours it. A run
takes the attributes it doesn't set from the cell, and a line break starts a new paragraph.

Rich text in a single format is saved as ordinary text, its format becoming the cell's font,
except for what a cell's font can't hold: a superscript or subscript, an underline's colour, and
underlines other than single and double. `getRichTextString` reads rich text made in LibreOffice
too, and gives `nothing` for a cell with no formatted runs. Writing a new value to the cell drops
its runs, as LibreOffice does. A streamed sheet ([`streamods`](@ref)) can't hold rich text: a
`RichTextString` with formatted runs there is an error.

### Styled strings

With [StyledStrings.jl](https://github.com/JuliaLang/StyledStrings.jl) loaded, a styled string is
rich text wherever a `RichTextString` is taken: in a cell and in a chart's titles. Each region's
faces become a run that holds what they change from the default face, so the rest is the cell's:

```julia
using StyledStrings

types["A11"] = styled"A {bold:styled} string, {italic,(fg=#0000ff):in blue}, {(underline=(red,curly)):wavy}"
getRichTextString(types, "A11")    # "styled" bold; "in blue" italic and blue; "wavy" with a red wavy underline
```

- **Faces:** a font, a height (half points kept), weights from semibold up as bold, italic and
  oblique as italic, a foreground colour, an underline and strike-through. Named faces, faces that
  inherit others, your `faces.toml` and `withfaces` all apply.
- **Colours:** a named colour (`red`, `bright_blue`) is the colour StyledStrings draws it in.
- **Underlines:** straight, double, curly (`"wavy"`), dotted and dashed, with their colour.
- **Left out:** what LibreOffice can't show, so that a styled string made for any destination
  still works here: a background colour, which LibreOffice doesn't keep in a cell's text or a chart
  title, inverse text, which it doesn't have, and all formatting in a point's label or a streamed
  sheet, where only the text is written. (A `RichTextString` with formatting there is an error.)
