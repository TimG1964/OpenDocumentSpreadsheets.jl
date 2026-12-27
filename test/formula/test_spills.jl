# Formulas that spill (LibreOffice 27.2's `loext:spill`) written with `setFormula(…; spill=true)`: what is
# stored, what later edits do to them, and what LibreOffice makes of them, by version.

using OpenDocumentSpreadsheets:
    ODSError,
    CellRange,
    getFormula,
    getArrayFormulas,
    getSpillRanges,
    getMergedCells,
    mergeCells,
    insertRows,
    insertColumns,
    deleteRows,
    deleteColumns,
    addtable!

const SPILL_SAMPLE = joinpath(DATA, "lo272", "lo-formulas.fods")
spilt(ws) = string.(getSpillRanges(ws))
function _spill_text(path)
    endswith(path, ".fods") && return read(path, String)
    return String(
        ZipArchives.zip_readentry(ZipArchives.ZipReader(read(path)), "content.xml")
    )
end
# A sheet whose C2:D4 are a spill's results, as LibreOffice would have saved them.
function spill_sheet()
    xf = newods("S")
    sh = xf["S"]
    sh["A1:A6"] = collect(1:6)
    setFormula(sh, "C2:D4"; val="=A1:B3*2", spill=true)
    return xf, sh
end

@testset "setFormula with spill=true" begin
    xf = newods("Data")
    sh = xf["Data"]
    sh["A1:A4"] = ["b", "a", "c", "a"]
    sh["E2"] = 99                                   # inside the range given: emptied
    @test setFormula(sh, "E1:E3"; val="=UNIQUE(A1:A4)", spill=true) ==
        "of:=COM.MICROSOFT.UNIQUE([.A1:.A4])"
    @test setFormula(sh, "K1:K3"; val="=A1*2") == "of:=[.A1]*2"
    @test setFormula(sh, "F1"; val="=SORT(A1:A4)", spill=true) ==
        "of:=COM.MICROSOFT.SORT([.A1:.A4])"
    setFormula(sh, "G1:G4"; val="=A1:A4", array=true)
    @test spilt(sh) == ["E1:E3", "F1:F1"] && string.(getArrayFormulas(sh)) == ["G1:G4"]
    @test ismissing(sh["E2"])
    @test getFormula(sh, "E1") == getFormula(sh, "E3") == "=UNIQUE(A1:A4)"
    @test getFormula(sh, "E1"; raw=true) == "of:=COM.MICROSOFT.UNIQUE([.A1:.A4])" &&
        getFormula(sh, "E3"; raw=true) === nothing
    for ext in ("ods", "fods")
        p = writeods(joinpath(mktempdir(), "s.$ext"), xf)
        t = _spill_text(p)
        @test occursin(
            "table:number-matrix-columns-spanned=\"1\" table:number-matrix-rows-spanned=\"3\" loext:spill=\"true\" table:formula=\"of:=COM.MICROSOFT.UNIQUE(",
            t,
        )
        @test count("loext:spill=\"true\"", t) == 2 && occursin("xmlns:loext=", t)
        r = openods(p)["Data"]
        @test spilt(r) == spilt(sh) && string.(getArrayFormulas(r)) == ["G1:G4"]
    end
    # false is as if left out; both is an error, and nothing changes
    setFormula(sh, "H1:H2"; val="=A1", spill=false)
    @test getFormula(sh, "H2") == "=A2" && length(spilt(sh)) == 2
    @test_throws ODSError setFormula(sh, "I1"; val="=A1:A4", spill=true, array=true)
    @test_throws ODSError setFormula(sh, "I1:I2"; val="=A1:A4", spill=true, array=true)
    @test getFormula(sh, "I1") === nothing
    # one over another, and a file that has no loext yet
    setFormula(sh, "E1:F4"; val="=A1:B4", spill=true)
    @test spilt(sh) == ["E1:F4"]
    p = writeods(joinpath(mktempdir(), "plain.ods"), newods("P"))
    xf = openods(p; mode="rw")
    setFormula(xf["P"], "B2:B4"; val="=A1:A3", spill=true)
    @test spilt(openods(writeods(joinpath(mktempdir(), "p.ods"), xf))["P"]) == ["B2:B4"]
end

@testset "writing over a spill" begin
    # its first cell: the formula goes, and its other results
    for f in (
        s -> s["C2"] = 5,
        s -> s["B2:C2"] = 5,
        s -> setFormula(s, "C2"; val="=5"),
        s -> s["C2"] = missing,
        s -> s["B1:E5"] = missing,
        s -> setFormula(s, "C2:D4"; val="=1"),
    )
        _, sh = spill_sheet()
        f(sh)
        @test isempty(spilt(sh)) && getFormula(sh, "C4") in (nothing, "=1")
    end
    # another: it is kept, and the formula has one cell
    for f in (
        s -> s["D3"] = 7,
        s -> s[3, 1:4] = 7,
        s -> s["D3:E9"] = 7,
        s -> setFormula(s, "D3"; val="=7"),
        s -> setFormula(s, "D3:D5"; val="=A1:A3", array=true),
        s -> setFormula(s, "D3:D5"; val="=A1:A3", spill=true),
    )
        _, sh = spill_sheet()
        f(sh)
        @test "C2:C2" in spilt(sh) && getFormula(sh, "C2") == "=A1:B3*2"
        @test isequal(sh["D3"], 7) || getFormula(sh, "D3") !== nothing
        @test getFormula(sh, "D2") === nothing
    end
    # the results read from a file go too: they are no longer a formula's
    xf = openods(SPILL_SAMPLE; mode="rw")
    sh = xf["Spill"]
    @test !ismissing(sh["E3"])
    sh["E2"] = 77
    @test sh["E2"] == 77 && ismissing(sh["E3"]) && ismissing(sh["E4"])
    @test "E1:E1" in spilt(sh)
    r = openods(writeods(joinpath(mktempdir(), "w.fods"), xf))["Spill"]
    @test r["E2"] == 77 && ismissing(r["E3"]) && "E1:E1" in spilt(r)
    # part of a fixed array is still refused, and then a spill in the same write is as it was
    _, sh = spill_sheet()
    setFormula(sh, "F2:F4"; val="=A1:A3", array=true)
    @test_throws ODSError sh["D3:F3"] = 1
    @test spilt(sh) == ["C2:D4"]
    # merging
    @test_throws ODSError mergeCells(sh, "C3:D3")
    @test spilt(sh) == ["C2:D4"] && getMergedCells(sh) === nothing
end

@testset "emptying cells of a spill" begin
    ranges(s) = string.(OpenDocumentSpreadsheets.getSpillRanges(s))
    # its other cells: the formula fills them again
    for empty! in (
        s -> s["D3"] = missing,
        s -> s["D3"] = nothing,
        s -> s["D3:E6"] = missing,
        s -> s["D3:D5"] = [missing, missing, 7],
        s -> s[3, :] = missing,
    )
        _, sh = spill_sheet()
        empty!(sh)
        @test ranges(sh) == ["C2:D4"]
        @test getFormula(sh, "C2") == "=A1:B3*2" && sh["D3"] === missing
    end
    # its first cell: the formula goes
    for ref in ("C2", "C2:C3", "C2:D4", "B1:C2")
        _, sh = spill_sheet()
        sh[ref] = missing
        @test isempty(ranges(sh)) && getFormula(sh, "C2") === nothing
        @test all(ismissing, sh["C2:D4"])
    end
    # one value among the empty ones blocks it
    _, sh = spill_sheet()
    sh["D2:D4"] = [missing, 5, missing]
    @test ranges(sh) == ["C2:C2"] && isequal(vec(sh["D2:D4"]), [missing, 5, missing])
end

@testset "a spill, when lines are inserted and deleted" begin
    for (f, want) in (
        (s -> insertRows(s, 1), ["C3:D5"]),
        (s -> insertRows(s, 2), ["C3:D5"]),
        (s -> insertRows(s, 3), ["C2:D5"]),
        (s -> insertRows(s, 5), ["C2:D4"]),
        (s -> insertColumns(s, "C"), ["D2:E4"]),
        (s -> insertColumns(s, "D"), ["C2:E4"]),
        (s -> deleteRows(s, 1), ["C1:D3"]),
        (s -> deleteRows(s, 2), String[]),
        (s -> deleteRows(s, 4), ["C2:D3"]),
        (s -> deleteRows(s, "2:4"), String[]),
        (s -> deleteRows(s, "1:3"), String[]),
        (s -> deleteColumns(s, "D"), ["C2:C4"]),
        (s -> deleteColumns(s, "C"), String[]),
    )
        xf, sh = spill_sheet()
        f(sh)
        @test spilt(sh) == want
        @test spilt(openods(writeods(joinpath(mktempdir(), "l.ods"), xf))["S"]) == want
    end
    # in a file read, the results left behind go
    xf = openods(SPILL_SAMPLE; mode="rw")
    sh = xf["Spill"]
    deleteColumns(sh, "F:H")
    insertRows(sh, 2)
    @test "E1:E5" in spilt(sh) && all(ismissing, [sh[r, 5] for r in 2:5])
    r = openods(writeods(joinpath(mktempdir(), "i.fods"), xf))["Spill"]
    @test spilt(r) == spilt(sh) && all(ismissing, [r[i, 5] for i in 2:5])
    # past the sheet's end
    xf = newods("S")
    sh = xf["S"]
    m = SheetCore.MAX_ROWS
    setFormula(sh, CellRange(CellRef(m - 2, 1), CellRef(m, 1)); val="=B1:B3", spill=true)
    insertRows(sh, 5)
    @test spilt(sh) == ["A$(m - 1):A$m"]
end

@testset "a spill and a table" begin
    xf = newods("S")
    sh = xf["S"]
    sh["A1:B4"] = ["k" "n"; 3 1; 1 2; 2 3]
    addtable!(sh, "A1:B4"; name="Tbl")
    setFormula(sh, "D1:D3"; val="=SORT(Tbl[k])", spill=true)
    @test getFormula(sh, "D1"; raw=true) ==
        "of:=COM.MICROSOFT.SORT([\$S.\$A\$2:.\$A\$4])"
    setFormula(sh, "B2:B4"; val="=A2:A4*2", spill=true)
    @test_throws ODSError setAutoFilter(sh, "A1:B4"; sort="A")
    @test spilt(sh) == ["D1:D3", "B2:B4"]
end

# LibreOffice 27.2 fits each to its results; earlier versions fill the range given.
@testset "LibreOffice's results, by version" begin
    if lo_ok(v"24.8"; what="formulas that spill, written here")
        dir = mktempdir()
        xf = newods("Data")
        sh = xf["Data"]
        sh["A1:A4"] = [3, 1, 3, 2]
        for rng in ("C1:C3", "D1:D2", "E1:E4", "F1", "G1:G3")
            setFormula(sh, rng; val="=UNIQUE(A1:A4)", spill=true)
        end
        sh["G2"] = "mine"                          # in the way
        f = writeods(joinpath(dir, "f.ods"), xf)
        lo_convert(
            f, "fods"; outdir=joinpath(dir, "lo"), profile=lo_profile_url(mktempdir())
        )
        r = openods(joinpath(dir, "lo", "f.fods"))["Data"]
        col(c) = Any[
            (e=geterror(r, CellRef(i, c)); isempty(e) ? r[i, c] : e) for i in 1:4
        ]
        full = Any[3, 1, 2, missing]
        new = lo_version(SOFFICE) >= v"27.2"
        @test isequal(col(3), full)
        @test isequal(col(4), new ? full : Any[3, 1, missing, missing])
        @test isequal(col(5), new ? full : Any[3, 1, 2, "#N/A"])
        @test isequal(col(6), new ? full : Any[3, missing, missing, missing])
        @test isequal(col(7), Any[new ? "#SPILL!" : 3, "mine", missing, missing])
        @test !new || spilt(r) == ["C1:C3", "D1:D3", "E1:E3", "F1:F3", "G1:G1"]
    end
end
