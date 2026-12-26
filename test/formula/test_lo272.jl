# Files LibreOffice 27.2 saved (data/lo272): what it added is kept through every kind of edit and in both
# file forms: formulas that spill (`loext:spill`), a note's time in UTC, the histogram's outer bins and
# the correlation circle. Checked by LibreOffice 27.2 where it is installed.

using OpenDocumentSpreadsheets:
    ODSError,
    getFormula,
    setFormula,
    ui_to_openformula,
    render_ui_formula,
    addDefinedName,
    addtable!,
    getArrayFormulas,
    getComment,
    addComment,
    setPageSetup,
    insertRows,
    insertColumns,
    deleteRows,
    copysheet!
using OpenDocumentSpreadsheets.Charts

const LO272 = joinpath(DATA, "lo272")
const LO272_FORMULAS = joinpath(LO272, "lo-formulas.fods")
spills(ws) =
    [string(a) for a in OpenDocumentSpreadsheets._cached_store(ws).arrays if a.spill]
fixed(ws) =
    [string(a) for a in OpenDocumentSpreadsheets._cached_store(ws).arrays if !a.spill]
function content272(path)
    endswith(path, ".fods") && return read(path, String)
    return String(
        ZipArchives.zip_readentry(ZipArchives.ZipReader(read(path)), "content.xml")
    )
end
# The start tag of the cell with formula `f`.
function cell_tag(text, f)
    return first(
        m.match for m in eachmatch(r"<table:table-cell[^>]*>", text) if
        occursin("table:formula=\"$f\"", m.match)
    )
end
# `xf` saved in both forms: (its text, the file read again) of each.
function saved272(xf)
    return map(("ods", "fods")) do ext
        p = writeods(joinpath(mktempdir(), "s.$ext"), xf)
        return content272(p), openods(p; mode="rw")
    end
end

@testset "formulas that spill, read" begin
    xf = openods(LO272_FORMULAS)
    sh = xf["Spill"]
    # F1's is blocked by F2: saved without an area
    @test spills(sh) == ["C1:C3", "E1:E4", "F1:F1", "J43:K44"] && fixed(sh) == ["H1:H3"]
    @test [sh[r, 3] for r in 1:3] == Int64[3, 1, 2] && geterror(sh, "F1") == "#SPILL!"
    for scan in (true, false)                      # the byte scanner, and the cursor walk
        r = OpenDocumentSpreadsheets.SheetReader(sh.entry.node, xf.styles; scan)
        while OpenDocumentSpreadsheets.next_row!(r) !== nothing
        end
        @test [string(a) => a.spill for a in r.arrays] == [
            "C1:C3" => true,
            "E1:E4" => true,
            "F1:F1" => true,
            "H1:H3" => false,
            "J43:K44" => true,
        ]
    end
end

@testset "formulas that spill, kept: $what" for (what, edit, want) in (
    ("nothing changed", sh -> nothing, ["C1:C3", "E1:E4", "F1:F1", "J43:K44"]),
    ("another row", sh -> (sh["N30"] = 1), ["C1:C3", "E1:E4", "F1:F1", "J43:K44"]),
    ("the same row", sh -> (sh["N1"] = 1), ["C1:C3", "E1:E4", "F1:F1", "J43:K44"]),
    ("a row inserted", sh -> insertRows(sh, 10), ["C1:C3", "E1:E4", "F1:F1", "J44:K45"]),
    (
        "a column inserted",
        sh -> insertColumns(sh, 1),
        ["D1:D3", "F1:F4", "G1:G1", "K43:L44"],
    ),
    ("a row deleted", sh -> deleteRows(sh, 20), ["C1:C3", "E1:E4", "F1:F1", "J42:K43"]),
)
    xf = openods(LO272_FORMULAS; mode="rw")
    edit(xf["Spill"])
    @test spills(xf["Spill"]) == want
    for (text, back) in saved272(xf)
        @test count("loext:spill=\"true\"", text) == 4
        @test spills(back["Spill"]) == want && length(fixed(back["Spill"])) == 1
        @test occursin("xmlns:loext=", text)
    end
end

@testset "formulas that spill, kept: a sheet copied" begin
    xf = openods(LO272_FORMULAS; mode="rw")
    new = copysheet!(xf["Spill"], "Copy")
    xf["Copy"]["N1"] = 1
    for (text, back) in saved272(xf)
        @test count("loext:spill=\"true\"", text) == 8
        @test spills(back["Copy"]) ==
            spills(back["Spill"]) ==
            ["C1:C3", "E1:E4", "F1:F1", "J43:K44"]
    end
end

@testset "an area written as LibreOffice writes it" begin
    xf = openods(LO272_FORMULAS; mode="rw")
    xf["Spill"]["N1"] = 1
    text = saved272(xf)[1][1]
    @test occursin(
        "table:number-matrix-columns-spanned=\"1\" table:number-matrix-rows-spanned=\"3\" loext:spill=\"true\" table:formula=",
        cell_tag(text, "of:=COM.MICROSOFT.UNIQUE([.A1:.A4])"),
    )
    # writing over all of one drops it, with its mark
    xf["Spill"]["C1:C3"] = 0
    @test spills(xf["Spill"]) == ["E1:E4", "F1:F1", "J43:K44"]
    @test count("loext:spill", saved272(xf)[1][1]) == 3
    # a fixed array formula has none
    new = newods("S")
    setFormula(new["S"], "A1:A2"; val="=B1:B2*2", array=true)
    @test !occursin("loext", saved272(new)[1][1])
end

@testset "a note's time in UTC" begin
    xf = openods(joinpath(LO272, "lo-table-note.fods"); mode="rw")
    sh = xf["Data"]
    utc = "loext:date-utc=\"2026-12-26T18:42:37Z\""
    @test occursin(utc, content272(joinpath(LO272, "lo-table-note.fods")))
    nd = OpenDocumentSpreadsheets._note_at(sh, 3, 4)
    @test occursin(utc, OpenDocumentSpreadsheets._note_xml(nd))
    @test occursin(
        utc, OpenDocumentSpreadsheets._note_xml(OpenDocumentSpreadsheets._copy_note(nd))
    )
    insertRows(sh, 1)
    for (text, back) in saved272(xf)
        @test occursin(utc, text) && getComment(back["Data"], "D4").text == "a note"
    end
    # one written again has a new date, and not the old one's time
    addComment(sh, "D4", "another")
    @test all(t -> !occursin("loext:date-utc", t[1]), saved272(xf))
end

@testset "page style attributes kept" begin
    xml = replace(
        read(LO272_FORMULAS, String),
        "<style:master-page style:name=\"Default\"" => "<style:master-page style:name=\"Default\" loext:is-first-page-header-enabled=\"false\"",
    )
    xf = openods(IOBuffer(xml); mode="rw")
    setPageSetup(xf["Spill"]; orientation=:landscape)
    p = writeods(joinpath(mktempdir(), "p.fods"), xf)
    m = match(r"<style:master-page style:name=\"PageStyle_[^>]*>", read(p, String))
    @test m !== nothing &&
        occursin("loext:is-first-page-header-enabled=\"false\"", m.match)
end

@testset "charts" begin
    path = joinpath(LO272, "lo-charts.ods")
    xf = openods(path; mode="rw")
    hist, circle = getCharts(xf)
    @test getChartKind(hist) === :histogram && getChartKind(circle) === :correlationCircle
    @test getChartTypes(circle) == [:correlationCircle]
    @test length(getChartSeries(circle)) == 1
    for f in (
        c -> addSeries(c, "A1:A6"),
        c -> setSeriesRange(c, 1; values="A1:A5"),
        c -> refreshChartData(c),
        c -> makeCombo(c),
        c -> addSeriesTrendline(c, 1, :linear),
        c -> setSeriesErrorBars(c, 1; type=:fixed, value=1),
    )
        @test_throws ODSError f(circle)
    end
    @test refreshChartData(xf) == 0                # both are skipped
    # an edit that isn't about its kind keeps what LibreOffice wrote
    setChartTitleText(circle, "Circle")
    setChartTitleText(hist, "Bins")
    p = writeods(joinpath(mktempdir(), "c.ods"), xf)
    r = ZipArchives.ZipReader(read(p))
    objs = join(
        String(ZipArchives.zip_readentry(r, n)) for
        n in ZipArchives.zip_names(r) if occursin(r"^[^/]+/content\.xml$", n)
    )
    for a in (
        "loext:class=\"loext:correlation-circle\"",
        "loext:use-underflow-bin=\"true\"",
        "loext:underflow-bin-value=\"2\"",
        "loext:overflow-bin-value=\"10\"",
    )
        @test occursin(a, objs)
    end
    @test getChartKind.(getCharts(openods(p))) == [:histogram, :correlationCircle]
end

# What LibreOffice 27.2 stores for a formula typed into it. The last column is what it is shown as again,
# where that isn't the formula typed.
const TYPED272 = [
    ("=LET(f,LAMBDA(x,x+1),f(3))", "COM.MICROSOFT.LET(_xlpm.f;COM.MICROSOFT.LAMBDA(_xlpm.x;_xlpm.x+1);_xlpm.f(3))"),
    ("=LET(X,2,x+1)", "COM.MICROSOFT.LET(_xlpm.X;2;_xlpm.x+1)"),
    ("=LET(sum,3,sum+SUM(1,2))", "COM.MICROSOFT.LET(_xlpm.sum;3;_xlpm.sum+SUM(1;2))"),
    ("=LAMBDA(x,LAMBDA(y,x+y))(1)(2)", "COM.MICROSOFT.LAMBDA(_xlpm.x;COM.MICROSOFT.LAMBDA(_xlpm.y;_xlpm.x+_xlpm.y))(1)(2)"),
    ("=LET(x,1,LAMBDA(x,x*2)(5)+x)", "COM.MICROSOFT.LET(_xlpm.x;1;COM.MICROSOFT.LAMBDA(_xlpm.x;_xlpm.x*2)(5)+_xlpm.x)"),
    ("=LET(x.y,2,x.y*2)", "COM.MICROSOFT.LET(_xlpm.x.y;2;_xlpm.x.y*2)"),
    ("=MAP(A1:A4,LAMBDA(x,x*2))", "COM.MICROSOFT.MAP([.A1:.A4];COM.MICROSOFT.LAMBDA(_xlpm.x;_xlpm.x*2))"),
    ("=REDUCE(0,A1:A4,LAMBDA(a,b,a+b))", "COM.MICROSOFT.REDUCE(0;[.A1:.A4];COM.MICROSOFT.LAMBDA(_xlpm.a;_xlpm.b;_xlpm.a+_xlpm.b))"),
    ("=SCAN(0,A1:A4,LAMBDA(a,b,a+b))", "COM.MICROSOFT.SCAN(0;[.A1:.A4];COM.MICROSOFT.LAMBDA(_xlpm.a;_xlpm.b;_xlpm.a+_xlpm.b))"),
    ("=BYCOL(A1:B4,LAMBDA(r,SUM(r)))", "COM.MICROSOFT.BYCOL([.A1:.B4];COM.MICROSOFT.LAMBDA(_xlpm.r;SUM(_xlpm.r)))"),
    ("=MAKEARRAY(2,2,LAMBDA(r,c,r*c))", "COM.MICROSOFT.MAKEARRAY(2;2;COM.MICROSOFT.LAMBDA(_xlpm.r;_xlpm.c;_xlpm.r*_xlpm.c))"),
    ("=ARRAYTOTEXT(A1:A4)", "COM.MICROSOFT.ARRAYTOTEXT([.A1:.A4])"),
    ("=BYROW(A1:B4,STDEV.S)", "COM.MICROSOFT.BYROW([.A1:.B4];COM.MICROSOFT.STDEV.S)"),
    ("=REDUCE(0,A1:A4,sum)", "COM.MICROSOFT.REDUCE(0;[.A1:.A4];SUM)", "=REDUCE(0,A1:A4,SUM)"),
    ("=SUM(C1#)", "SUM([.C1]#)"),
    ("=SUM(S.C1#)", "SUM([S.C1]#)"),
    (raw"=SUM($S.$C$1#)", raw"SUM([$S.$C$1]#)"),
    ("=SUM(spot#)", "SUM(spot#)"),
    ("=ROWS(C1#)*2", "ROWS([.C1]#)*2"),
    ("=IFERROR(#SPILL!,7)", "IFERROR(#SPILL!;7)"),
    ("=1+@A1:A4*2", "1+[.A1:.A4]*2", "=1+A1:A4*2"),
    ("=@spot", "spot", "=spot"),
    ("=@INDEX(A1:A4,2)", "INDEX([.A1:.A4];2)", "=INDEX(A1:A4,2)"),
]

@testset "27.2's functions and notation" begin
    for (ui, stored, back...) in TYPED272
        @test ui_to_openformula(ui) == "of:=" * stored
        @test render_ui_formula("=" * stored) == (isempty(back) ? ui : back[1])
    end
    @test ui_to_openformula("=SUM('My sheet'.A1#)") == "of:=SUM(['My sheet'.A1]#)"
    # an @ in text or a quoted name is kept
    @test ui_to_openformula("=\"a@b\"&'x@y'.A1") == "of:=\"a@b\"&['x@y'.A1]"
    @test ui_to_openformula("='file:///a@b.ods'#Total") == "of:='file:///a@b.ods'#Total"
    # a bare name is a function's only as the last argument of a function that takes one
    @test ui_to_openformula("=IF(A1,concat,1)") == "of:=IF([.A1];concat;1)"
    @test ui_to_openformula("=MAP(A1:A4,concat+1)") == "of:=COM.MICROSOFT.MAP([.A1:.A4];concat+1)"
    @test ui_to_openformula("=BYROW(A1:A4") == "of:=COM.MICROSOFT.BYROW([.A1:.A4]"
end

@testset "LAMBDA's optional parameters" begin
    ui = "=LAMBDA(x,[y],IF(ISOMITTED(y),x,x+y))(2)"
    stored = "of:=COM.MICROSOFT.LAMBDA(_xlpm.x;_xlop.y;IF(COM.MICROSOFT.ISOMITTED(_xlpm.y);_xlpm.x;_xlpm.x+_xlpm.y))(2)"
    @test ui_to_openformula(ui) == stored && ui_to_openformula(replace(ui, "[y]" => "_xlop.y")) == stored
    ws = newods()[1]
    setFormula(ws, "A1"; val=ui)
    @test getFormula(ws, "A1"; raw=true) == stored && getFormula(ws, "A1") == ui
    setFormula(ws, "B1:B2"; val="=LAMBDA( [Y] ,IF(ISOMITTED(y),A1,y))()")
    @test getFormula(ws, "B2"; raw=true) ==
        "of:=COM.MICROSOFT.LAMBDA( _xlop.Y;IF(COM.MICROSOFT.ISOMITTED(_xlpm.y);[.A2];_xlpm.y))()"
    # nested, with the same name inside
    @test ui_to_openformula("=LAMBDA([y],LAMBDA([y],y)(1)+y)(2)") ==
        "of:=COM.MICROSOFT.LAMBDA(_xlop.y;COM.MICROSOFT.LAMBDA(_xlop.y;_xlpm.y)(1)+_xlpm.y)(2)"
    # in a table with a column of that name: a LAMBDA's parameter is not the column, all else is
    xf = newods()
    ws = xf[1]
    ws["A1"] = "y"
    ws["B1"] = "Price (EUR), net"
    ws["C1"] = "z"
    for r in 2:3, c in 1:3
        ws[r, c] = r * c
    end
    addtable!(ws, "A1:C3"; name="Tbl")
    n = ws.name
    setFormula(ws, "C2"; val="=LAMBDA(x,[y],x+SUM([y]))(1)+[@y]")
    @test getFormula(ws, "C2"; raw=true) ==
        "of:=COM.MICROSOFT.LAMBDA(_xlpm.x;_xlop.y;_xlpm.x+SUM([\$$n.\$A\$2:.\$A\$3]))(1)+[\$$n.\$A2]"
    setFormula(ws, "E1"; val="=LAMBDA([y],SUM(Tbl[Price (EUR), net],y))()")
    @test getFormula(ws, "E1"; raw=true) ==
        "of:=COM.MICROSOFT.LAMBDA(_xlop.y;SUM([\$$n.\$B\$2:.\$B\$3];_xlpm.y))()"
    addDefinedName(xf, "AddOpt", "=LAMBDA(a,[b],a+b)")
    @test occursin("_xlop.b", content272(writeods(joinpath(mktempdir(), "n.fods"), xf)))
end

@testset "a spill's cells, when rows move" begin
    xf = newods()
    ws = xf[1]
    addDefinedName(xf, "spilt", "=$(ws.name).\$C\$5#")
    setFormula(ws, "A1"; val="=SUM(C5#)+SUM(\$C\$5#)+SUM(spilt#)")
    insertRows(ws, 3; count=2)
    @test getFormula(ws, "A1") == "=SUM(C7#)+SUM(\$C\$7#)+SUM(spilt#)"
    text = content272(writeods(joinpath(mktempdir(), "n.fods"), xf))
    @test occursin("table:expression=\"[$(ws.name).\$C\$7]#\"", text)
    deleteRows(ws, 7)
    @test getFormula(ws, "A1") == "=SUM(#REF!#)+SUM(#REF!#)+SUM(spilt#)"
end

@testset "LibreOffice 27.2 opens them, and its formulas still spill" begin
    if lo_ok(v"27.2"; what="formulas that spill")
        dir = mktempdir()
        xf = openods(LO272_FORMULAS; mode="rw")
        sh = xf["Spill"]
        sh["A5"] = 9
        sh["A2"] = 7                               # another distinct value: 3, 7, 2
        sh["F2"] = missing                         # F1 is no longer blocked
        f = writeods(joinpath(dir, "s.fods"), xf)
        lo_convert(
            f, "ods"; outdir=joinpath(dir, "lo"), profile=lo_profile_url(mktempdir())
        )
        r = openods(joinpath(dir, "lo", "s.ods"))["Spill"]
        @test spills(r) == ["C1:C3", "E1:E4", "F1:F4", "J43:K44"]
        @test [r[i, 3] for i in 1:3] == Int64[3, 7, 2]
        @test [r[i, 6] for i in 1:4] == Int64[2, 3, 3, 7]
    end
end

@testset "LibreOffice 27.2 calculates them" begin
    if lo_ok(v"27.2"; what="LAMBDA and its helper functions")
        dir = mktempdir()
        xf = newods()
        ws = xf[1]
        for (r, v) in enumerate((3, 1, 3, 2))
            ws[r, 1] = v
        end
        addDefinedName(xf, "AddOpt", "=LAMBDA(a,[b],IF(ISOMITTED(b),a,a+b))")
        cases = [
            "=LAMBDA(x,[y],IF(ISOMITTED(y),x,x+y))(2)" => 2,
            "=LAMBDA(x,[y],IF(ISOMITTED(y),x,x+y))(2,5)" => 7,
            "=LET(f,LAMBDA(x,x+1),F(3))" => 4,
            "=LET(sum,3,sum+SUM(1,2))" => 6,
            "=SUM(MAP(A1:A4,LAMBDA(x,x*2)))" => 18,
            "=REDUCE(0,A1:A4,sum)" => 9,
            "=SUM(SCAN(0,A1:A4,LAMBDA(a,b,a+b)))" => 23,
            "=SUM(BYROW(A1:A4,LAMBDA(r,SUM(r))))" => 9,
            "=BYCOL(A1:A4,VAR.P)" => 0.6875,
            "=SUM(MAKEARRAY(2,2,LAMBDA(r,c,r*c)))" => 9,
            "=LEN(ARRAYTOTEXT(A1:A4))" => 10,
            "=IFERROR(#SPILL!,7)" => 7,
            "=AddOpt(4)+AddOpt(4,1)" => 9,
        ]
        for (r, (f, _)) in enumerate(cases)
            setFormula(ws, r, 5; val=f)
        end
        f = writeods(joinpath(dir, "f.ods"), xf)
        lo_convert(
            f, "fods"; outdir=joinpath(dir, "lo"), profile=lo_profile_url(mktempdir())
        )
        r = openods(joinpath(dir, "lo", "f.fods"))[1]
        for (i, (f, want)) in enumerate(cases)
            @test (f, r[i, 5]) == (f, want)
        end
    end
end
