```@meta
CurrentModule = OpenDocumentSpreadsheets
```

# Formulas

OpenDocumentSpreadsheets reads and writes formulas in the notation LibreOffice shows in its formula
bar: `=SUM(A1:B2,1)`, `=AVERAGE(A1:A10,'Other sheet'.B2)`. In the file, OpenDocument stores them in
OpenFormula syntax (`of:=SUM([.A1:.B2];1)`), which `raw = true` reads and writes.

```julia
using OpenDocumentSpreadsheets
using OpenDocumentSpreadsheets: getFormula

ods = newods("Prices")
sh = ods["Prices"]
sh["A1:C1"] = ["Item" "Price" "With VAT"]
sh["A2:B4"] = ["Tea" 3.5; "Cake" 4.25; "Soup" 6]
setFormula(sh, "C2:C4"; val = "=B2*1.2")      # =B2*1.2, =B3*1.2, =B4*1.2
setFormula(sh, "C5"; val = "=SUM(C2:C4)")
setFormula(sh, "D5"; val = "of:=[.C5]/3", raw = true)

getFormula(sh, "C5")                # "=SUM(C2:C4)"
getFormula(sh, "C5"; raw = true)    # "of:=SUM([.C2:.C4])"
```

```@raw html
<!-- shot: formulas cells=5x6 cursor=C5 bar -->
```
![LibreOffice with the cursor on C5: the formula bar shows =SUM(C2:C4), and the sheet lists three items with their prices, a With VAT column of formulas, their sum in C5 and a third of it in D5](../images/formulas.png)

Over a range, the formula given is the first cell's, and its relative references shift from cell to
cell, as when LibreOffice fills a range. A `$` keeps a row or column fixed (`=B2*$E$1`).

## The notation

- English function names, with `,` between arguments.
- In inline arrays, `,` between columns and `;` between rows (`{1,2;3,4}`).
- References name their sheet with `.` (`Sheet2.A1`), as in LibreOffice.
- Functions that LibreOffice stores under another name are translated with LibreOffice's table of names:
  `IFS` is stored as `COM.MICROSOFT.IFS`, `CEILING.XCL` as `COM.MICROSOFT.CEILING`, and so on.

`getFormula` and the getters on other pages are public but not exported: import them by name, as
above, or write `OpenDocumentSpreadsheets.getFormula`.

## Formulas that refer to a table

A formula can refer to a [database range](tables.md) by the names of the range and its columns:

```julia
sh["F1:H1"] = ["Fruit" "Qty" "Cost"]
sh["F2:G3"] = ["Apple" 10; "Pear" 4]
addtable!(sh, "F1:H3"; name = "Fruit")
setFormula(sh, "H2:H3"; val = "=[@Qty]*2")              # each row's own Qty
setFormula(sh, "J1"; val = "=SUM(Fruit[Qty])")          # the whole column

getFormula(sh, "J1")                # "=SUM($Prices.$G$2:$G$3)"
getFormula(sh, "H3")                # "=$Prices.$G3*2"
```

- `Fruit[Qty]` is a column's data, `Fruit[[Qty]:[Cost]]` several columns', and `Fruit[#All]`,
  `Fruit[#Headers]`, `Fruit[#Data]` and `Fruit[#Totals]` a part of the range.
- `[@Qty]` is the cell in the formula's own row. A formula in the range can leave its name out;
  elsewhere, write `Fruit[@Qty]`.
- They are stored as cell references, as LibreOffice saves them. A reference follows inserted and
  deleted rows as any other does, but doesn't take in rows that [`appendtable!`](@ref) adds at the
  end: write the formula again after adding them.
- An unknown range or column is an error.

## Array formulas

An array formula is one formula over a range, whose results fill the range: in LibreOffice, it is
entered by selecting the range and pressing Ctrl+Shift+Enter. `array = true` writes one.

```julia
using OpenDocumentSpreadsheets: getArrayFormulas

sh["L1"] = "Items"
setFormula(sh, "L2:L4"; val = "=SORT(A2:A4)", array = true)            # Cake, Soup, Tea
setFormula(sh, "M2:M4"; val = "=B2:B4*1.2", array = true)              # one formula, three results
setFormula(sh, "M5"; val = "=SUM(B2:B4*(B2:B4>4))", array = true)    # one result: 10.25

getFormula(sh, "M3")                # "{=B2:B4*1.2}": every cell of the range shows it in braces
getArrayFormulas(sh)                # [L2:L4, M2:M4, M5:M5]
```

- **The range is fixed.** LibreOffice fills the range it is given and doesn't spill into the cells
  next to it. Give a range the size of the results: in a larger one, LibreOffice shows `#N/A` in the
  cells left over, and a smaller one shows only part of the results.
- **Its cells change together**, as in LibreOffice: writing to part of an array formula is an
  error, and writing over all of it replaces it (`sh["M2:M4"] = missing` deletes it).
- **Rows and columns** can be inserted before or after it, and it moves. LibreOffice doesn't insert
  them inside it, or at its first row or column when it has more than one, and doesn't delete part
  of it: each of these is an error.
- **Functions** that return several values, such as `UNIQUE`, `SORT`, `FILTER` and `MMULT`, give all
  their results in an array formula. In an ordinary formula, LibreOffice shows only the first.

## Results

OpenDocumentSpreadsheets doesn't calculate formulas. A formula written here has no result until the
file is opened in LibreOffice (or another spreadsheet program), which calculates it. A formula read
from a file gives the result LibreOffice last saved with it.

### Results that go out of date

After a change to a cell, the formulas that use it still have their old results, and so do the formulas
that use those. OpenDocumentSpreadsheets can't correct them, and reads and saves them as they were:

```julia
setFormula(sh, "F5"; val = "=2*B2")     # suppose LibreOffice has saved the file since, with F5's result
sh["B2"] = 50                           # F5 still reads as the old result
clearFormulaValues(ods)                 # every formula in the file now reads as `missing`
```

Excel calculates every formula when it opens the saved file. **LibreOffice doesn't**, unless its
settings say so: it calculates array formulas and numbers in cells without formatting, but shows the
old results of other formulas (text, dates, percentages, `TRUE` and `FALSE`, and any cell with
formatting of its own). A formula saved without a result is always calculated.

So [`clearFormulaValues`](@ref) removes the results, and LibreOffice supplies new ones when it opens
the file. Call it just before saving. The formulas and formats stay, and so do all other values.

!!! warning "Old results can remain anywhere along a chain of formulas"
    With `=A1*2` in B1 and `=B1+1` in C1, a change to A1 puts both out of date. If only B1 is
    cleared, LibreOffice can show the new result in B1 beside the old one in C1, with nothing to
    tell them apart. `clearFormulaValues(sh, "B1")` and the other forms for some cells don't
    look for the formulas that use those cells. **After an edit, clear the whole file**, with
    `clearFormulaValues(ods)`.

    This removes results; it doesn't calculate new ones. Until a spreadsheet program has opened and
    saved the file, the cells read as `missing`, here and in any other program that doesn't
    calculate. [`readtable`](@ref) may then stop early or leave out rows, where a table's cells are
    formulas. So read what you need before clearing.

In LibreOffice, a file that has old results can be put right by whoever opens it:

- **Ctrl+Shift+F9** calculates every formula in the open file again.
- **Tools ▸ Options ▸ LibreOffice Calc ▸ Formula**, *Recalculation on File Load*, *ODF spreadsheet*:
  *Always recalculate* does so for every file opened. This is a setting of LibreOffice, not of the file,
  so a file can't ask for it.

## Not available

- **Formulas that spill**, whose results take as many cells as they need: LibreOffice's array
  formulas have a fixed range, so `setFormula`'s `spill` keyword is an error.
