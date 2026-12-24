# Array formulas: LibreOffice's own, read with both readers; `setFormula(…; array=true)`
# written and saved whole and patched; what LibreOffice refuses (writing, merging, inserting and deleting
# through part of one), and what moves; checked by LibreOffice where it is installed.

using OpenDocumentSpreadsheets:
    ODSError,
    CellRange,
    getFormula,
    getArrayFormulas,
    getMergedCells,
    mergeCells,
    insertRows,
    insertColumns,
    deleteRows,
    deleteColumns,
    copysheet!

const LO_ARRAYS = joinpath(DATA, "formula", "lo-arrays.fods")
atmp(name) = joinpath(mktempdir(), name)
areas(ws) = string.(getArrayFormulas(ws))

# The file's text of a sheet's cells (a flat file, or a zipped one's content.xml).
function _content(path)
    endswith(path, ".fods") && return read(path, String)
    r = ZipArchives.ZipReader(read(path))
    return String(ZipArchives.zip_readentry(r, "content.xml"))
end

@testset "array formulas LibreOffice wrote" begin
    xf = openods(LO_ARRAYS)
    sh = xf["Data"]
    @test areas(sh) ==
        ["E1:E6", "F1:F3", "G1:G5", "H1:H2", "I1:J6", "K1:K3", "L1:L1", "O1:P2"]
    # the formula on every cell of its area, in braces; stored only in the first
    @test getFormula(sh, "E1") == "{=B1:B6+C1:C6}" &&
        getFormula(sh, "E6") == "{=B1:B6+C1:C6}"
    @test getFormula(sh, "J4") == "{=SORT(A1:B6,2,-1)}" &&
        getFormula(sh, 2, 6) == "{=UNIQUE(A1:A6)}"
    @test getFormula(xf, "Data.K3") == "{=FILTER(B1:B6,A1:A6=\"a\")}"
    @test getFormula(sh, "E1"; raw=true) == "of:=[.B1:.B6]+[.C1:.C6]"
    @test getFormula(sh, "E2"; raw=true) === nothing
    @test getFormula(sh, "L1") == "{=SUM(B1:B6*C1:C6)}"
    # plain formulas whose results are arrays: LibreOffice shows the first, and doesn't spill
    @test getFormula(sh, "M1") == "=UNIQUE(A1:A6)" &&
        getFormula(sh, "M2") === nothing &&
        ismissing(sh["M2"])
    # the results LibreOffice saved, as values of the area's cells
    @test [sh[r, 5] for r in 1:6] == Int64[5, 8, 5, 9, 7, 17]
    @test [sh[r, 6] for r in 1:3] == ["b", "a", "c"] &&
        ismissing(sh["G4"]) &&
        geterror(sh, "G4") == "#N/A"
    @test sh["L1"] === Int64(107)
    # the same with the cache off
    xu = openods(LO_ARRAYS; enable_cache=false)
    @test getFormula(xu["Data"], "E6") == "{=B1:B6+C1:C6}" && areas(xu["Data"]) == areas(sh)
    # the byte scanner reads them as the cursor walk does
    for scan in (true, false)
        r = OpenDocumentSpreadsheets.SheetReader(sh.entry.node, xf.styles; scan)
        while OpenDocumentSpreadsheets.next_row!(r) !== nothing
        end
        @test string.(r.arrays) == areas(sh)
    end
end

@testset "setFormula with array=true" begin
    xf = newods("Data")
    sh = xf["Data"]
    sh["A1:A4"] = ["b", "a", "c", "a"]
    sh["B1:B4"] = [3, 1, 4, 1]
    sh["E2"] = 99                                   # inside the area: emptied
    @test setFormula(sh, "E1:E4"; val="=B1:B4*2", array=true) === nothing
    @test setFormula(sh, "F1"; val="=SUM(B1:B4*B1:B4)", array=true) ==
        "of:=SUM([.B1:.B4]*[.B1:.B4])"
    setFormula(sh, CellRange("G1:G3"); val="=UNIQUE(A1:A4)", array=true)
    @test areas(sh) == ["E1:E4", "F1:F1", "G1:G3"]
    @test ismissing(sh["E2"]) &&
        getFormula(sh, "E3") == "{=B1:B4*2}" &&
        getFormula(sh, "G3") == "{=UNIQUE(A1:A4)}"
    # stored as LibreOffice stores them: the spans on the first cell, the others without a formula
    for ext in ("ods", "fods")
        p = writeods(atmp("a.$ext"), xf)
        t = _content(p)
        @test occursin(
            "table:number-matrix-columns-spanned=\"1\" table:number-matrix-rows-spanned=\"4\" table:formula=\"of:=[.B1:.B4]*2\"",
            t,
        )
        @test occursin(
            "table:number-matrix-columns-spanned=\"1\" table:number-matrix-rows-spanned=\"1\" table:formula=\"of:=SUM(",
            t,
        )
        @test count("number-matrix-columns-spanned", t) == 3 &&
            count("COM.MICROSOFT.UNIQUE", t) == 1
        @test areas(openods(p)["Data"]) == areas(sh)
    end
    # replacing an array with another over the same cells, or over all of it and more
    setFormula(sh, "E1:E4"; val="=B1:B4*3", array=true)
    @test areas(sh) == ["E1:E4", "F1:F1", "G1:G3"] && getFormula(sh, "E4") == "{=B1:B4*3}"
    setFormula(sh, "E1:F4"; val="=B1:C4", array=true)
    @test areas(sh) == ["E1:F4", "G1:G3"]
    # `spill` is not LibreOffice's: an error that explains
    err = try
        setFormula(sh, "H1"; val="=UNIQUE(A1:A4)", spill=true)
        nothing
    catch e
        e
    end
    @test err isa ODSError && occursin("array=true", err.msg)
    @test_throws ODSError setFormula(sh, "H1"; val="=UNIQUE(A1:A4)", spill=false)
end

@testset "part of an array: refused, and nothing changes" begin
    function sheet()
        xf = newods("S")
        sh = xf["S"]
        sh["A1:A6"] = collect(1:6)
        setFormula(sh, "C2:D4"; val="=A1:A3*2", array=true)
        return xf, sh
    end
    _, sh = sheet()
    snapshot(sh) = (
        areas(sh),
        [getFormula(sh, r, c) for r in 1:6, c in 1:5],
        [sh[r, c] for r in 1:6, c in 1:5],
    )
    before = snapshot(sh)
    for f in [
        s -> s["C3"] = 1,
        s -> s["D4"] = missing,
        s -> s["B2:C2"] = 0,
        s -> s["C1:C3"] = [1, 2, 3],
        s -> s[CellRef("B4")] = [1, 2],
        s -> s[CellRef("D3")] = [1 2; 3 4],
        s -> s[3, 1:4] = 0,
        s -> setFormula(s, "C3"; val="=1"),
        s -> setFormula(s, "C1:C2"; val="=1"),
        s -> setFormula(s, "D4:D5"; val="=1", array=true),
        s -> mergeCells(s, "C2:C3"),
        s -> mergeCells(s, "B4:C5"),
        s -> insertRows(s, 2),
        s -> insertRows(s, 4),
        s -> insertColumns(s, "C"),
        s -> insertColumns(s, 4),
        s -> deleteRows(s, 3),
        s -> deleteRows(s, "1:2"),
        s -> deleteColumns(s, "D"),
        s -> deleteRows(s, [1, 3]),
    ]
        err = try
            f(sh)
            nothing
        catch e
            e
        end
        @test err isa ODSError && occursin(r"array formula in `?C2:D4", err.msg)
        @test isequal(snapshot(sh), before)
    end
    # messages that say what LibreOffice allows
    err = try
        insertRows(sh, 2)
        nothing
    catch e
        e
    end
    @test occursin("before row 1 or after row 4", err.msg)
    # what LibreOffice allows: lines before and after, a write and a merge over all of it
    insertRows(sh, 1)
    insertRows(sh, 6)
    insertColumns(sh, "B")
    insertColumns(sh, "F")
    @test areas(sh) == ["D3:E5"] && getFormula(sh, "E5") == "{=A2:A4*2}"
    deleteRows(sh, 1)
    deleteColumns(sh, "B")
    @test areas(sh) == ["C2:D4"]
    mergeCells(sh, "B1:E5")
    @test areas(sh) == ["C2:D4"] && getMergedCells(sh) == [CellRange("B1:E5")]
    _, sh = sheet()
    sh["B1:E5"] = missing
    @test isempty(areas(sh)) && getFormula(sh, "C2") === nothing
    _, sh = sheet()
    setFormula(sh, "C2:D4"; val="=1")             # a plain formula over all of it
    @test isempty(areas(sh)) && getFormula(sh, "D3") == "=1"
    _, sh = sheet()
    deleteRows(sh, 2:4)                             # all its rows: it goes
    @test isempty(areas(sh))
    _, sh = sheet()
    deleteColumns(sh, "C:D")
    @test isempty(areas(sh))
    # an array one line deep moves when a line is inserted at it
    xf = newods("S")
    sh = xf["S"]
    setFormula(sh, "C2:D2"; val="=1", array=true)
    setFormula(sh, "F5:F7"; val="=1", array=true)
    insertRows(sh, 2)
    @test_throws ODSError insertColumns(sh, "D")
    insertColumns(sh, "F")
    @test areas(sh) == ["C3:D3", "G6:G8"]
    # pushed off the sheet
    xf = newods("S")
    sh = xf["S"]
    setFormula(
        sh,
        CellRange(CellRef(SheetCore.MAX_ROWS - 2, 1), CellRef(SheetCore.MAX_ROWS - 1, 1));
        val="=1",
        array=true,
    )
    @test_throws ODSError insertRows(sh, 5; count=3)
end

@testset "array formulas in a file opened for editing" begin
    p = atmp("lo.fods")
    cp(LO_ARRAYS, p)
    xf = openods(p; mode="rw")
    sh = xf["Data"]
    sh["A10"] = "x"                                 # edits elsewhere and in an anchor's row: patched
    sh["Q1"] = 2
    setFormula(sh, "R1:R2"; val="=B1:B2", array=true)
    out = writeods(atmp("p.fods"), xf)
    @test areas(openods(out)["Data"]) == [areas(openods(LO_ARRAYS)["Data"]); "R1:R2"]
    t = _content(out)
    @test count("number-matrix-columns-spanned", t) == 9
    # moved by row inserts, and gone with deleted rows, in the patched file
    xf = openods(p; mode="rw")
    sh = xf["Data"]
    @test_throws ODSError insertRows(sh, 1)         # the arrays start on row 1 (refused, as LibreOffice refuses it)
    insertRows(sh, 8; count=2)
    deleteColumns(sh, "L:N")                        # the one-cell array L1 and two plain formulas
    out = writeods(atmp("q.fods"), xf)
    @test areas(openods(out)["Data"]) ==
        ["E1:E6", "F1:F3", "G1:G5", "H1:H2", "I1:J6", "K1:K3", "L1:M2"]
    # a sheet's copy has them too
    xf = openods(p; mode="rw")
    copysheet!(xf["Data"], "Copy")
    @test areas(xf["Copy"]) == areas(xf["Data"])
    out = writeods(atmp("c.fods"), xf)
    @test areas(openods(out)["Copy"]) == areas(xf["Data"])
    # sorting a range with one is refused, whether it was read or made here
    xf = openods(p; mode="rw")
    @test_throws ODSError setAutoFilter(xf["Data"], "D1:F6"; sort="E")
    x3 = newods("S")
    s3 = x3["S"]
    s3["A1:A4"] = ["h", 3, 1, 2]
    setFormula(s3, "B2:B4"; val="=A2:A4*2", array=true)
    @test_throws ODSError setAutoFilter(s3, "A1:B4"; sort="A")
end

@testset "LibreOffice computes and keeps the array formulas written here" begin
    if lo_ok(; what="the array formula oracle")
        dir = mktempdir()
        profile = lo_profile_url(joinpath(dir, "lo-profile"))
        xf = newods("Data")
        sh = xf["Data"]
        sh["A1:A4"] = [3, 1, 4, 1]
        sh["B1:B4"] = [2, 7, 1, 8]
        setFormula(sh, "D1:D4"; val="=A1:A4*B1:B4", array=true)
        setFormula(sh, "E1:F2"; val="=A1:B2+1", array=true)
        setFormula(sh, "G1"; val="=SUM(A1:A4*B1:B4)", array=true)
        setFormula(sh, "H1:H5"; val="=A1:A4", array=true)      # a larger area: #N/A left over
        f1 = writeods(joinpath(dir, "n.ods"), xf)
        p = joinpath(dir, "e.fods")
        cp(LO_ARRAYS, p)
        x2 = openods(p; mode="rw")
        s2 = x2["Data"]
        s2["B1"] = 30                                               # an input changed: LibreOffice recomputes
        insertRows(s2, 8)
        setFormula(s2, "R1:R2"; val="=B1:B2*2", array=true)
        f2 = writeods(joinpath(dir, "p.fods"), x2)
        lo_convert([f1, f2], "ods"; outdir=joinpath(dir, "lo"), profile=profile)
        r = openods(joinpath(dir, "lo", "n.ods"))["Data"]
        @test areas(r) == areas(sh)
        @test [r[i, 4] for i in 1:4] == Int64[6, 7, 4, 8]
        @test [r[i, j] for i in 1:2, j in 5:6] == Int64[4 3; 2 8] && r["G1"] === Int64(25)
        @test r["H4"] === Int64(1) && geterror(r, "H5") == "#N/A"
        @test getFormula(r, "D3") == "{=A1:A4*B1:B4}"
        r2 = openods(joinpath(dir, "lo", "p.ods"))["Data"]
        @test areas(r2) == [areas(openods(LO_ARRAYS)["Data"]); "R1:R2"]
        @test r2["E1"] === Int64(32) && r2["R1"] === Int64(60) && r2["R2"] === Int64(2)
    end
    if lo_ok(v"24.8"; what="the UNIQUE, SORT and FILTER array oracle")
        dir = mktempdir()
        profile = lo_profile_url(joinpath(dir, "lo-profile"))
        xf = newods("Data")
        sh = xf["Data"]
        sh["A1:A6"] = ["b", "a", "c", "a", "b", "a"]
        sh["B1:B6"] = [3, 1, 4, 1, 5, 9]
        setFormula(sh, "D1:D3"; val="=UNIQUE(A1:A6)", array=true)
        setFormula(sh, "E1:F6"; val="=SORT(A1:B6,2,-1)", array=true)
        setFormula(sh, "G1:G3"; val="=FILTER(B1:B6,A1:A6=\"a\")", array=true)
        lo_convert(
            writeods(joinpath(dir, "u.ods"), xf),
            "ods";
            outdir=joinpath(dir, "lo"),
            profile=profile,
        )
        r = openods(joinpath(dir, "lo", "u.ods"))["Data"]
        @test [r[i, 4] for i in 1:3] == ["b", "a", "c"]
        @test [r[i, 6] for i in 1:6] == Int64[9, 5, 4, 3, 1, 1] && r["E1"] == "a"
        @test [r[i, 7] for i in 1:3] == Int64[1, 1, 9]
    end
end
