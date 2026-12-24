# Styled strings (StyledStrings.jl) as rich text, through the package's extension: in cells and chart
# titles, each region's faces as a run of what they change from the default face; what LibreOffice
# can't hold an error; LibreOffice reading ours.

using StyledStrings
using OpenDocumentSpreadsheets: getRichTextString, getFont
import OpenDocumentSpreadsheets.Charts as SSC

const O_SS = OpenDocumentSpreadsheets
_SR(t, a...) = RichTextRun(t, isempty(a) ? nothing : Pair{Symbol,Any}[a...])
_ssruns(g) = g === nothing ? nothing : [(r.text, O_SS._norm_atts(r.atts)) for r in g.runs]

# StyledStrings' palette, as it draws a named colour
const _SS_RED = "A51C2C"
const _SS_BLUE = "195EB3"

StyledStrings.addface!(
    :ods_test_face => StyledStrings.Face(; foreground=0xff7700, weight=:bold)
)
StyledStrings.addface!(
    :ods_test_child => StyledStrings.Face(; inherit=:ods_test_face, slant=:italic)
)

const _SS_CASES = [
    styled"plain {bold:B} {red:R}" => RichTextString(
        _SR("plain "), _SR("B", :bold => true), _SR(" "), _SR("R", :color => _SS_RED)
    ),
    styled"a{(fg=#00ff00),italic:G}" =>
        RichTextString(_SR("a"), _SR("G", :color => "00FF00", :italic => true)),
    styled"{bold:a{italic:b}c}" => RichTextString(
        _SR("a", :bold => true),
        _SR("b", :bold => true, :italic => true),
        _SR("c", :bold => true),
    ),
    styled"x{(height=150):big}{(height=105):half}" =>
        RichTextString(_SR("x"), _SR("big", :size => 15), _SR("half", :size => 10.5)),
    styled"x{(weight=semibold):S}{(weight=medium):M}{(weight=black):K}" => RichTextString(
        _SR("x"), _SR("S", :bold => true), _SR("M"), _SR("K", :bold => true)
    ),
    styled"x{(slant=oblique):o}{(font=Arial):f}{strikethrough:s}" => RichTextString(
        _SR("x"),
        _SR("o", :italic => true),
        _SR("f", :name => "Arial"),
        _SR("s", :strike => true),
    ),
    styled"x{underline:u}{(underline=red):r}" => RichTextString(
        _SR("x"),
        _SR("u", :under => true),
        _SR("r", :under => true, :underColor => _SS_RED),
    ),
    styled"x{(underline=(blue,curly)):c}{(underline=(nothing,double)):d}{(underline=(nothing,dotted)):o}{(underline=(nothing,dashed)):h}" =>
        RichTextString(
            _SR("x"),
            _SR("c", :under => "wavy", :underColor => _SS_BLUE),
            _SR("d", :under => "double"),
            _SR("o", :under => "dotted"),
            _SR("h", :under => "dash"),
        ),
    styled"x{ods_test_face:f}{ods_test_child:c}" => RichTextString(
        _SR("x"),
        _SR("f", :color => "FF7700", :bold => true),
        _SR("c", :color => "FF7700", :bold => true, :italic => true),
    ),
    # a line break starts the next paragraph's first run, as the cell's runs are read
    styled"one\n{bold:two}" => RichTextString(_SR("one"), _SR("\ntwo", :bold => true)),
    styled"x{italic:π≈}y" => RichTextString(_SR("x"), _SR("π≈", :italic => true), _SR("y")),
    styled"a < b & {bold:c > d}" =>
        RichTextString(_SR("a < b & "), _SR("c > d", :bold => true)),
]

@testset "styled strings in cells" begin
    xf = newods("S")
    ws = xf["S"]
    for (k, (s, want)) in enumerate(_SS_CASES)
        ws[k, 1] = s
        @test (k, ws[k, 1]) == (k, String(s))
        @test (k, getRichTextString(ws, k, 1)) == (k, want)
    end
    # a SubString of a styled string keeps its part's faces
    ws["B1"] = SubString(styled"xx{bold:yy}zz", 2, 5)
    @test getRichTextString(ws, "B1") ==
        RichTextString(_SR("x"), _SR("yy", :bold => true), _SR("z"))
    # no faces: plain text; one face throughout: plain text with the cell's font
    ws["B2"] = styled"plain"
    @test ws["B2"] == "plain" && getRichTextString(ws, "B2") === nothing
    ws["B3"] = styled"{bold,(fg=#ff0000):all}"
    @test ws["B3"] == "all" && getRichTextString(ws, "B3") === nothing
    f = getFont(ws, "B3").font
    @test haskey(f, "b") && f["color"]["rgb"] == "FFFF0000"
    ws["B4"] = styled""
    ws["B6"] = ""
    @test isequal(ws["B4"], ws["B6"])
    # faces that override others for a while
    StyledStrings.withfaces(:ods_test_face => StyledStrings.Face(foreground=0x0000ff)) do
        ws["B5"] = styled"x{ods_test_face:f}"
    end
    @test getRichTextString(ws, "B5") ==
        RichTextString(_SR("x"), _SR("f", :color => "0000FF"))
    # vectors, ranges and tables go through the same writes
    ws["C1:C2"] = [styled"{bold:v}w", "plain"]
    @test getRichTextString(ws, "C1") ==
          RichTextString(_SR("v", :bold => true), _SR("w")) && ws["C2"] == "plain"
    # what LibreOffice can't hold in a cell's text is left out, as other backends of a styled string do
    ws["D1"] = styled"x{inverse:i}{(bg=yellow):y}{(bg=yellow),bold:z}"
    @test ws["D1"] == "xiyz" &&
        getRichTextString(ws, "D1") == RichTextString(_SR("xiy"), _SR("z", :bold => true))
    ws["D2"] = styled"x{(fg=nosuchcolour):n}"
    # an unknown name: no colour. `rgbcolor` gives one magenta, indistinguishable from a real one
    # (JuliaLang/StyledStrings.jl#134 asks for a way to tell)
    isdefined(StyledStrings, :rgbcolor) ||
        @test getRichTextString(ws, "D2") === nothing && ws["D2"] == "xn"
    # saved and read back, and LibreOffice reading ours
    mktempdir() do dir
        p = joinpath(dir, "s.ods")
        writeods(p, xf)
        b = readods(p)["S"]
        @test all(k -> getRichTextString(b, k, 1) == _SS_CASES[k][2], eachindex(_SS_CASES))
        if lo_ok()
            out = joinpath(dir, "lo")
            lo_convert(
                p, "ods"; outdir=out, profile=lo_profile_url(joinpath(dir, "profile"))
            )
            lo = readods(joinpath(out, "s.ods"))["S"]
            for (k, (_, want)) in enumerate(_SS_CASES)
                @test (k, _ssruns(getRichTextString(lo, k, 1))) == (k, _ssruns(want))
            end
        end
    end
end

@testset "styled strings in chart titles" begin
    xf = newods("Data")
    ws = xf["Data"]
    for i in 1:4
        ws[i, 1] = "m$i"
        ws[i, 2] = i
    end
    c = SSC.addChart(
        ws,
        :column;
        anchor="D1:J15",
        title=styled"{bold:Rich} {(underline=(red,curly)):title}",
        xtitle=styled"plain",
    )
    SSC.addSeries(c, "B1:B4"; categories="A1:A4")
    SSC.setAxisTitleText(c, :y, styled"£{italic:k}")
    # a run's bold, italic and underline; `nothing` for none (LibreOffice gives a plain run empty properties)
    _tp(r) =
        if r.props === nothing
            nothing
        else
            (
                x=(r.props.bold, r.props.italic, r.props.under);
                all(isnothing, x) ? nothing : x
            )
        end
    tr(t) = [(r.text, _tp(r)) for p in t.paragraphs for r in p.runs]
    want = [
        ("Rich", (true, nothing, nothing)),
        (" ", nothing),
        ("title", (nothing, nothing, :wavy)),
    ]
    @test tr(SSC.getChartTitleText(c)) == want
    @test SSC.getAxisTitle(c, :x) == "plain"
    @test tr(SSC.getAxisTitleText(c, :y)) ==
        [("£", nothing), ("k", (nothing, true, nothing))]
    SSC.setChartTitleText(c, styled"{bold:new}")
    @test tr(SSC.getChartTitleText(c)) == [("new", (true, nothing, nothing))]
    # a point's label: LibreOffice keeps no formatting of part of one, so a styled string is its text;
    # a RichTextString with formats is refused
    SSC.setLabelText(c, 1, 2, styled"plain label")
    SSC.setLabelText(c, 1, 3, styled"x{bold:y}")
    @test_throws O_SS.ODSError SSC.setLabelText(
        c, 1, 4, RichTextString(_SR("x"), _SR("y", :bold => true))
    )
    mktempdir() do dir
        p = joinpath(dir, "l.ods")
        writeods(p, xf)
        z = ZipArchives.ZipReader(read(p))
        t = join(
            String(ZipArchives.zip_readentry(z, n)) for n in ZipArchives.zip_names(z) if
            occursin("Object", n) && endswith(n, "content.xml")
        )
        @test occursin("<text:span>plain label</text:span>", t) &&
            occursin("<text:span>xy</text:span>", t)
    end
    # a histogram's title, and a chart sheet's
    h = SSC.addChartEx(
        ws, :histogram, "B1:B4"; anchor="D20:J35", title=styled"{italic:spread}"
    )
    @test tr(SSC.getChartTitleText(h)) == [("spread", (nothing, true, nothing))]
    SSC.setChartTitleText(h, styled"{bold:again}")
    @test tr(SSC.getChartTitleText(h)) == [("again", (true, nothing, nothing))]
    cs = SSC.addChart(xf, :column; sheetname="CS", title=styled"{bold:sheet}")
    @test tr(SSC.getChartTitleText(cs)) == [("sheet", (true, nothing, nothing))]
    mktempdir() do dir
        p = joinpath(dir, "c.ods")
        writeods(p, xf)
        @test tr(SSC.getChartTitleText(SSC.getCharts(readods(p))[1])) ==
            [("new", (true, nothing, nothing))]
        if lo_ok()
            out = joinpath(dir, "lo")
            lo_convert(
                p, "ods"; outdir=out, profile=lo_profile_url(joinpath(dir, "profile"))
            )
            lc = SSC.getCharts(readods(joinpath(out, "c.ods")))[1]
            @test tr(SSC.getChartTitleText(lc)) == [("new", (true, nothing, nothing))]
            @test tr(SSC.getAxisTitleText(lc, :y)) ==
                [("£", nothing), ("k", (nothing, true, nothing))]
        end
    end
end

@testset "styled strings in streamed sheets" begin
    mktempdir() do dir
        p = joinpath(dir, "st.ods")
        streamods(p) do s
            sh = addsheet!(s, "S")
            writerow!(sh, [styled"plain", 1])
            writerow!(sh, [styled"x{bold:y}"])                    # its text: a streamed sheet keeps no runs
            @test_throws O_SS.ODSError writerow!(
                sh, [1, RichTextString(_SR("x"), _SR("y", :bold => true))]
            )
            writerow!(sh, [RichTextString(_SR("no "), _SR("formats"))])
        end
        ws = readods(p)["S"]
        @test ws["A1"] == "plain" && ws["A2"] == "xy" && ws["A3"] == "no formats"   # the refused row isn't written
    end
end
