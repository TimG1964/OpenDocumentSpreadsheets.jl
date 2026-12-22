# `clearFormulaValues`: the results of formulas removed from cells, sheets and files; what stays; saved
# and patched; edited files saved without results that may be out of date (`keep_results`); and that LibreOffice then calculates them, where it is installed.

using OpenDocumentSpreadsheets:
    ODSError,
    CellRange,
    SheetCore,
    getFormula,
    getArrayFormulas,
    getcell,
    getFont,
    getComment,
    getMergedCells,
    getDataValidation,
    insertRows

const CFV_ROWS = """
<table:table-row><table:table-cell office:value-type="float" office:value="2"><text:p>2</text:p></table:table-cell>
<table:table-cell table:formula="of:=[.A1]*2" office:value-type="float" office:value="4"><text:p>4</text:p></table:table-cell>
<table:table-cell table:formula="of:=[.B1]+1" office:value-type="float" office:value="5"><text:p>5</text:p></table:table-cell></table:table-row>
<table:table-row><table:table-cell office:value-type="string"><text:p>plain</text:p></table:table-cell>
<table:table-cell table:formula="of:=&quot;a&quot;" office:value-type="string" office:string-value="a"><text:p>a</text:p></table:table-cell>
<table:table-cell table:formula="of:=IF([.A1]&gt;9;&quot;big&quot;;&quot;&quot;)" office:value-type="string" office:string-value=""><text:p/></table:table-cell></table:table-row>
<table:table-row><table:table-cell office:value-type="boolean" office:boolean-value="true"><text:p>TRUE</text:p></table:table-cell>
<table:table-cell table:formula="of:=TRUE()" office:value-type="boolean" office:boolean-value="true"><text:p>TRUE</text:p></table:table-cell>
<table:table-cell table:formula="of:=1/0" office:value-type="string" office:string-value="" calcext:value-type="error"><text:p>#DIV/0!</text:p></table:table-cell></table:table-row>
<table:table-row><table:table-cell office:value-type="date" office:date-value="2026-01-02"><text:p>2026-01-02</text:p></table:table-cell>
<table:table-cell table:formula="of:=[.A4]+1" office:value-type="date" office:date-value="2026-01-03"><text:p>2026-01-03</text:p></table:table-cell>
<table:table-cell table:formula="of:=TIME(1;2;3)" office:value-type="time" office:time-value="PT01H02M03S"><text:p>01:02:03</text:p></table:table-cell></table:table-row>
<table:table-row><table:table-cell/>
<table:table-cell table:formula="of:=0.5" office:value-type="percentage" office:value="0.5"><text:p>50%</text:p></table:table-cell>
<table:table-cell table:formula="of:=3" office:value-type="currency" office:currency="GBP" office:value="3"><text:p>£3</text:p></table:table-cell></table:table-row>
<table:table-row table:number-rows-repeated="3"><table:table-cell/>
<table:table-cell table:number-columns-repeated="2" table:formula="of:=[.\$A\$1]" office:value-type="float" office:value="2"><text:p>2</text:p></table:table-cell></table:table-row>
<table:table-row><table:table-cell/>
<table:table-cell table:number-matrix-columns-spanned="2" table:number-matrix-rows-spanned="2" table:formula="of:=[.\$A\$1]*{1;2|3;4}" office:value-type="float" office:value="2"><text:p>2</text:p></table:table-cell>
<table:table-cell office:value-type="float" office:value="4"><text:p>4</text:p></table:table-cell></table:table-row>
<table:table-row><table:table-cell/>
<table:table-cell office:value-type="float" office:value="6"><text:p>6</text:p></table:table-cell>
<table:table-cell office:value-type="float" office:value="8"><text:p>8</text:p></table:table-cell></table:table-row>
"""
const CFV_FILE = """
<?xml version="1.0" encoding="UTF-8"?>
<office:document xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" xmlns:table="urn:oasis:names:tc:opendocument:xmlns:table:1.0" xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0" xmlns:of="urn:oasis:names:tc:opendocument:xmlns:of:1.2" xmlns:calcext="urn:org:documentfoundation:names:experimental:calc:xmlns:calcext:1.0" office:version="1.4" office:mimetype="application/vnd.oasis.opendocument.spreadsheet">
<office:body><office:spreadsheet><table:table table:name="S">$(CFV_ROWS)</table:table>
<table:table table:name="T"><table:table-row><table:table-cell table:formula="of:=[S.A1]" office:value-type="float" office:value="2"><text:p>2</text:p></table:table-cell></table:table-row></table:table>
</office:spreadsheet></office:body></office:document>"""
cfv() = openods(IOBuffer(CFV_FILE); mode="rw")

# 10 formulas of one cell each in B1:C5, six in B6:C8, and an array formula over B9:C10
const CFV_FORMULAS = [(r, c) for r in 1:8 for c in 2:3]

@testset "the whole file, a sheet" begin
    xf = cfv()
    s = xf["S"]
    plain = [s[r, 1] for r in 1:5]
    formulas = [getFormula(s, r, c) for r in 1:10, c in 2:3]
    @test s["B1"] === Int64(4) &&
        s["B4"] == Date(2026, 1, 3) &&
        iserror(s, "C3") &&
        string.(getArrayFormulas(s)) == ["B9:C10"]
    @test clearFormulaValues(xf) === 18                       # an array formula is one
    @test all(ismissing, s["B1:C10"]) && ismissing(xf["T"]["A1"]) && !iserror(s, "C3")
    @test all(rc -> getcell(s, rc...).datatype === :empty, CFV_FORMULAS)
    @test isequal([s[r, 1] for r in 1:5], plain)
    @test [getFormula(s, r, c) for r in 1:10, c in 2:3] == formulas && string.(getArrayFormulas(s)) == ["B9:C10"]
    @test clearFormulaValues(xf) === 0                        # none left
    xf = cfv()
    @test clearFormulaValues(xf["S"]) === 17 && xf["T"]["A1"] === Int64(2)
    @test clearFormulaValues(xf["T"]) === 1
end

@testset "the cells given" begin
    for (n, cells, target) in [
        (1, [(1, 2)], ("B1",)),
        (2, [(1, 2), (1, 3)], ("B1:C1",)),
        (2, [(1, 2), (1, 3)], (CellRange("A1:C1"),)),
        (9, [(r, 2) for r in 1:10], ("B:B",)),
        (6, [(r, c) for r in 2:4 for c in 2:3], ("2:4",)),
        (3, [(1, 2), (3, 3), (4, 2)], ("B1,C3,B4",)),
        (2, [(1, 2), (2, 2)], ("B1:B2,B2",)),
        (2, [(7, 2), (7, 3)], (7, :)),
        (1, [(7, 2)], (7, 2)),
        (9, [(r, 3) for r in 1:10], (:, 3)),
        (2, [(5, 3), (6, 3)], (5:6, 3:9)),
        (1, [(1, 2)], ("S.B1",)),
        (2, [(1, 2), (2, 2)], ("nm",)),
        (0, [], ("A1:A5",)),
        (0, [], ("X99",)),
        (17, [], (:,)),
        (17, [], (:, :)),
    ]
        xf = cfv()
        s = xf["S"]
        addDefinedName(xf, "nm", "S.B1:B2")
        before = s["A1:C10"]
        @test (target, clearFormulaValues(s, target...)) == (target, n)
        n == 17 && continue
        arr = any(rc -> rc[1] >= 9, cells)                    # all of an array formula's results, if any
        for r in 1:10, c in 1:3
            gone = (r, c) in cells || (arr && r >= 9 && c >= 2)
            @test (
                target, r, c, gone ? ismissing(s[r, c]) : isequal(s[r, c], before[r, c])
            ) == (target, r, c, true)
        end
        @test getFormula(s, "B7") == "=\$A\$1" && xf["T"]["A1"] === Int64(2)
    end
    # on the file, with the sheet
    xf = cfv()
    @test clearFormulaValues(xf, "S.B1:C1") == 2 &&
        clearFormulaValues(xf, "S!C10") == 1 &&
        clearFormulaValues(xf, "T.A:A") == 1
    @test ismissing(xf["S"]["B9"]) && xf["S"]["B8"] === Int64(2)
    addDefinedName(xf, "nm", "S.B2:C2")
    @test clearFormulaValues(xf, "nm") == 2
    @test_throws ODSError clearFormulaValues(xf["S"], "T.A1")
    @test_throws ODSError clearFormulaValues(xf["S"], "nonsense name")
    @test_throws Exception clearFormulaValues(xf, "None.A1")
    r = readods(IOBuffer(CFV_FILE))
    for f in (
        () -> clearFormulaValues(r),
        () -> clearFormulaValues(r["S"]),
        () -> clearFormulaValues(r["S"], "B1"),
        () -> clearFormulaValues(r, "S.B1"),
    )
        @test_throws ODSError f()
    end
    @test r["S"]["B1"] === Int64(4)
end

@testset "what the cells have besides stays, and the file is patched" begin
    xf = cfv()
    s = xf["S"]
    setFont(s, "B1"; bold=true)
    setFont(s, "C9"; bold=true)
    addComment(s, "B1", "a note")
    OpenDocumentSpreadsheets.addDataValidation(
        s, "B1"; type=:whole, operator=:greaterThan, formula1=1
    )
    mergeCells(s, "B5:B6")
    s["A1"] = 50
    base = writeods(joinpath(mktempdir(), "b.fods"), xf; keep_results=true)
    for ext in ("fods", "ods"), display_text in (true, false)
        x = openods(base; mode="rw")
        n = clearFormulaValues(x)
        @test n == 17                                          # the merge took B6's formula
        p = writeods(joinpath(mktempdir(), "c." * ext), x; display_text)
        y = readods(p)
        t = y["S"]
        @test all(ismissing, t["B1:C10"]) &&
            ismissing(y["T"]["A1"]) &&
            t["A1"] === Int64(50) &&
            t["A2"] == "plain"
        @test getFormula(t, "B1") == "=A1*2" &&
            getFormula(t, "C8") == "=\$A\$1" &&
            string.(getArrayFormulas(t)) == ["B9:C10"]
        @test haskey(getFont(t, "B1").font, "b") &&
            haskey(getFont(t, "C9").font, "b") &&
            getComment(t, "B1").text == "a note"
        @test getDataValidation(t, "B1") !== nothing &&
            string.(getMergedCells(t)) == ["B5:B6"]
    end
    # a save after clearing one cell changes that cell only
    x = cfv()
    clearFormulaValues(x["S"], "B1")
    p = split(read(writeods(joinpath(mktempdir(), "d.fods"), x), String), '\n')
    q = split(CFV_FILE, '\n')
    @test length(p) == length(q) && findall(p .!= q) == [2, 3, 4]   # 2 and 3: namespaces and columns, as any patched save adds
    @test p[4] == "<table:table-cell table:formula=\"of:=[.A1]*2\"/>"
    # before and after rows are inserted; and in a new file, saved whole
    x = cfv()
    s = x["S"]
    clearFormulaValues(s, "B1")
    insertRows(s, 1)
    @test clearFormulaValues(s, "C2") == 1
    t = readods(writeods(joinpath(mktempdir(), "e.ods"), x; keep_results=true))["S"]
    @test ismissing(t["B2"]) &&
        ismissing(t["C2"]) &&
        getFormula(t, "C2") == "=B2+1" &&
        t["B8"] === Int64(2)
    x = newods("N")
    setFormula(x["N"], "A1:A3"; val="=1")
    @test clearFormulaValues(x) == 0
end

# the results a saved file holds: S!B1, S!C10 (an array formula's) and T!A1
function _saved(xf; ext="ods", kw...)
    return (
        r=readods(writeods(joinpath(mktempdir(), "s." * ext), xf; kw...));
        (r[1]["B1"], r[1]["C10"], r[2]["A1"])
    )
end
const CFV_OLD = (Int64(4), Int64(8), Int64(2))
const CFV_NONE = (missing, missing, missing)

@testset "an edited file is saved without old results" begin
    edits = [
        "value" => x -> (x["S"]["A1"] = 50),
        "other sheet" => x -> (x["T"]["C5"] = "x"),
        "removed" => x -> (x["S"]["A1"] = missing),
        "formula" => x -> setFormula(x["S"], "F1"; val="=1"),
        "insertRows" => x -> insertRows(x["S"], 12),
        "deleteColumns" => x -> deleteColumns(x["S"], "E"),
        "addDefinedName" => x -> addDefinedName(x, "nm", "S.A1"),
        "merge" => x -> mergeCells(x["S"], "A1:A2"),
        "movesheet!" =>
            x -> (
                addsheet!(x, "U");
                movesheet!(x, "U"; before="T");
                movesheet!(x, "T"; before="U")
            ),
        "writetable!" => x -> writetable!(x["T"], (a=[1], b=[2]); anchor_cell="D1"),
        "sort" =>
            x -> (
                x["T"]["H1"]="h";
                x["T"]["H2"]=2;
                x["T"]["H3"]=1;
                setAutoFilter(x["T"], "H1:H3"; sort=1)
            ),
    ]
    for (name, f) in edits, ext in ("ods", "fods")
        x = cfv()
        f(x)
        n = length(x["S"].dirty)
        @test isequal((name, _saved(x; ext)), (name, CFV_NONE))
        # the file open still has them, and so does a save that keeps them
        @test (x["S"]["B1"], x["S"]["C10"], x["T"]["A1"]) === CFV_OLD &&
            length(x["S"].dirty) == n
        @test (name, _saved(x; ext, keep_results=true)) === (name, CFV_OLD)
    end
    # nothing that could change a result
    others = [
        "none" => identity,
        "font" => x -> setFont(x["S"], "B1"; bold=true),
        "note" => x -> addComment(x["S"], "A1", "n"),
        "addsheet!" => x -> addsheet!(x, "U"),
        "renamesheet!" => x -> renamesheet!(x["T"], "V"),
        "width" => x -> setColumnWidth(x["S"], "A"; width=20),
        "hidden" => x -> setRowHidden(x["S"], 2),
    ]
    for (name, f) in others
        x = cfv()
        f(x)
        @test (name, _saved(x)) === (name, CFV_OLD)
    end
    # hidden rows matter to SUBTOTAL and AGGREGATE
    x = openods(
        IOBuffer(replace(CFV_FILE, "of:=[.B1]+1" => "of:=SUBTOTAL(109;[.A1:.A9])"));
        mode="rw",
    )
    setFont(x["S"], "A1"; bold=true)
    @test _saved(x) === CFV_OLD
    setRowHidden(x["S"], 2)
    @test isequal(_saved(x), CFV_NONE)

    # formulas, formats, errors and the rest of the model are as they were after a save
    x = cfv()
    s = x["S"]
    foreach(c -> setFont(s, c; bold=true), ("B1", "C10"))
    s["A1"] = 50
    all_of(s) =
        [(getcell(s, r, c), getFormula(s, r, c), getFont(s, r, c)) for r in 1:11, c in 1:4]
    before = string(all_of(s))
    kept() = read(writeods(joinpath(mktempdir(), "k.fods"), x; keep_results=true), String)
    k = kept()
    a = read(writeods(joinpath(mktempdir(), "k.fods"), x), String)
    @test string(all_of(s)) == before && kept() == k != a && iserror(s, "C3")
    r = readods(IOBuffer(a))["S"]
    @test haskey(getFont(r, "C10").font, "b") &&
        getFormula(r, "C10") == getFormula(s, "C10") &&
        !iserror(r, "C3") &&
        r["A1"] === Int64(50)
    # a failed save puts them back too
    @test_throws Exception writeods(joinpath(mktempdir(), "no", "such", "folder.ods"), x)
    @test string(all_of(s)) == before

    # saveods, and the do-block form
    p = writeods(joinpath(mktempdir(), "f.ods"), cfv())
    x = openods(p; mode="rw")
    x["S"]["A1"] = 3
    saveods(x; keep_results=true)
    @test readods(p)["S"]["B1"] === Int64(4)
    openods(x -> (x["S"]["A1"] = 4), p; mode="rw")
    @test ismissing(readods(p)["S"]["B1"])
    io = IOBuffer()
    write(io, read(writeods(joinpath(mktempdir(), "g.ods"), cfv())))
    seekstart(io)
    x = openods(io; mode="rw")
    x["S"]["A1"] = 3
    saveods(x)
    @test ismissing(readods(IOBuffer(take!(copy(io))))["S"]["B1"])
end

if lo_ok(; what="the check that LibreOffice calculates cleared results")
    @testset "LibreOffice calculates what was cleared" begin
        dir = mktempdir()
        profile = lo_profile_url(joinpath(dir, "lo-profile"))
        x = cfv()
        # LibreOffice keeps the saved results of cells with formats of their own, and calculates plain number cells
        foreach(c -> setFont(x["S"], c; bold=true), ("B1", "C1"))
        src = writeods(joinpath(dir, "src.ods"), x)
        files = map(("old", "one", "cleared", "saved")) do name
            x = openods(src; mode="rw")
            x["S"]["A1"] = 50
            name == "one" && clearFormulaValues(x["S"], "B1")
            name == "cleared" && clearFormulaValues(x)
            writeods(joinpath(dir, name * ".fods"), x; keep_results=name != "saved")
        end
        lo_convert(collect(files), "ods"; outdir=joinpath(dir, "lo"), profile)
        old, one, new, saved = (
            readods(joinpath(dir, "lo", n * ".ods")) for
            n in ("old", "one", "cleared", "saved")
        )
        @test old["S"]["B1"] === Int64(4) && old["S"]["C1"] === Int64(5)       # why the function is there
        @test one["S"]["B1"] === Int64(100) && one["S"]["C1"] === Int64(5)     # why to clear the whole file
        for x in (new, saved)                                                  # cleared by hand, and by the save
            s = x["S"]
            @test s["B1"] === Int64(100) &&
                s["C1"] === Int64(101) &&
                s["B2"] == "a" &&
                x["T"]["A1"] === Int64(50)
            @test geterror(s, "C3") == "#DIV/0!" &&
                s["B8"] === Int64(50) &&
                s["B9:C10"] == [50 100; 150 200]
        end
    end
end
