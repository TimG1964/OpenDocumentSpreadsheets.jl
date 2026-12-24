# Formatting setters and LibreOffice's own options: each setter read back by
# its getter, the refusals, theme colours as LibreOffice's import resolves them,
# and LibreOffice keeping what is written (a round trip through LibreOffice, read with the getters).
# Uses `_ch`, `OC` and `_chart_data_sheet` from the files before.

# A line chart with every setter applied (the same chart for the in-process and LibreOffice checks).
function _setters_chart()
    xf, ws = _chart_data_sheet()
    c = OC.addChart(ws, :lineMarkers; anchor="H2:O18", title="T", xtitle="X", ytitle="Y")
    OC.addSeries(c, "B2:B7"; categories="A2:A7", name_ref="B1")
    OC.addSeries(c, "C2:C7"; name_ref="C1")
    OC.setSeriesLine(
        c, 1; color=OC.SchemeColor(:accent2; lumMod=75), width=2.5, dash=:sysDash, cap=:rnd
    )
    OC.setSeriesFill(c, 2, OC.SchemeColor(:accent3; lumMod=60, lumOff=40))
    OC.setMarker(c, 2; symbol=:diamond, size=9)
    OC.setMarker(c, 2; point=3, symbol=:x)
    OC.setLabelFlag(c, 1, :value, true)
    OC.setLabelFlag(c, 1, :categoryName, true)
    OC.setLabelText(c, 1, 4, "peak")
    OC.setLabelTextProp(c, 1, :bold, true)
    OC.setChartTitleTextProp(c, :size, 16)
    OC.setChartTitleTextProp(c, :fill, :accent1)
    OC.setChartTitleText(c, "New title")
    OC.setAxisTitleText(c, :x, "Months")
    OC.setAxisTitleTextProp(c, :y, :italic, true)
    OC.setLegendPos(c, :b; overlay=false, expansion=:wide)
    OC.setLegendEntryDeleted(c, [2], true)
    OC.setPlotAreaLine(c; color="333333", width=1)
    OC.setAxisMin(c, :y, 0)
    OC.setAxisMax(c, :y, 60)
    OC.setAxisMajorUnit(c, :y, 10)
    OC.setAxisMinorUnit(c, :y, 2)
    OC.setAxisMajorTickMark(c, :y, :cross)
    OC.setAxisMinorTickMark(c, :y, :in)
    OC.setAxisGridlines(c, :y; minor=true)
    OC.setAxisNumberFormatCode(c, :y, "0.0")
    OC.setAxisCrosses(c, :x, :min)
    OC.setAxisOrientation(c, :x, :maxMin)
    OC.setAxisTickLabelPos(c, :y, :low)
    OC.setAxisLine(c, :y; color="00FF00", width=1.5, dash=:dash)
    OC.addSeriesTrendline(c, 1, :poly; order=2, name="Fit", displayEquation=true)
    OC.setSeriesErrorBars(c, 2; type=:percent, value=10)
    OC.setAxisLabelArrangement(c, :x; stagger=:odd)
    return xf, c
end

# The properties the setters set, as the getters read them (compared between our file and LibreOffice's).
function _n(x)
    return replace(
        repr(x),
        "OpenDocumentSpreadsheets.Charts." => "",
        r"Dict\{String, String\}\(.*?\)\)" => "",
        r"Element <[^>]*>( \(\d+ child(ren)?\))?" => "",
    )
end
function _label_text(c, i, p)
    return (
        d=OC.getSeriesDataLabel(c, i, p);
        if d === nothing
            nothing
        else
            (
                t=OC.getDataLabelText(c, d);
                if t === nothing
                    nothing
                else
                    join(
                        r.text for q in t.paragraphs for r in q.runs if r.text !== nothing
                    )
                end
            )
        end
    )
end
const _SETTER_PROBES = [
    "line1" => c -> OC.getSeriesLine(c, 1).value,
    "fill1" => c -> OC.getSeriesFill(c, 1).value,
    "fill2" => c -> OC.getSeriesFill(c, 2).value,
    "marker2" => c -> (m=OC.getSeriesMarker(c, 2); (m.symbol, m.size)),
    "point2.3" =>
        c -> (
            m=OC.getDataPointMarker(
                c, only(filter(p -> p.idx == 2, OC.getSeriesDataPoints(c, 2)))
            );
            m === nothing ? nothing : m.symbol
        ),
    "labelflags" =>
        c -> (
            OC.getLabelFlag(c, 1, :value),
            OC.getLabelFlag(c, 1, :categoryName),
            OC.getLabelFlag(c, 1, :seriesName),
        ),
    "labeltext" => c -> _label_text(c, 1, 4),
    "labelbold" => c -> OC.getLabelTextProp(c, 1, :bold).value,
    "title" => c -> OC.getChartTitle(c),
    "titlerun" =>
        c ->
            (r=OC.getChartTitleTextProps(c).paragraphs[1].props.defprops; (r.size, r.fill)),
    "xtitle" => c -> OC.getAxisTitle(c, :x),
    "ytitleitalic" =>
        c -> OC.getAxisTitleTextProps(c, :y).paragraphs[1].props.defprops.italic,
    "legend" =>
        c -> (OC.getLegendPos(c), OC.getLegendOverlay(c), OC.getLegendEntryDeleted(c, 2)),
    "wall" => c -> (l=OC.getPlotAreaShapeProps(c).line; (l.width, l.fill.fgcolor.rgb)),
    "yscale" =>
        c -> (
            OC.getAxisMin(c, :y),
            OC.getAxisMax(c, :y),
            OC.getAxisMajorUnit(c, :y),
            OC.getAxisMinorUnit(c, :y),
        ),
    "yticks" =>
        c -> (
            OC.getAxisMajorTickMark(c, :y),
            OC.getAxisMinorTickMark(c, :y),
            OC.getAxisTickLabelPos(c, :y),
        ),
    "ygrid" => c -> OC.getAxisGridlines(c, :y),
    "yformat" =>
        c -> (OC.getAxisNumberFormatCode(c, :y), OC.getAxisNumberFormatLinked(c, :y)),
    "xcross" => c -> (OC.getAxisCrosses(c, :x), OC.getAxisOrientation(c, :x)),
    "yline" => c -> OC.getAxisShapeProps(c, :y).line,
    "trend" =>
        c -> [(t.kind, t.name, t.order, t.disp_eq) for t in OC.getSeriesTrendlines(c, 1)],
    "errbars" =>
        c -> [
            (e.direction, e.bar_type, e.value_type, e.value) for
            e in OC.getSeriesErrorBars(c, 2)
        ],
]

@testset "setters, read back" begin
    xf, c = _setters_chart()
    # a line series has one colour: its fill follows its line (LibreOffice's series colour)
    l1 = OC.getSeriesLine(c, 1).value
    @test l1.fill.fgcolor.rgb == "024F7A" &&
        OC.getSeriesFill(c, 1).value.fgcolor.rgb == "024F7A"
    @test l1.width ≈ 2.49 && l1.dash === :sysDash && l1.cap === :rnd
    @test OC.getSeriesFill(c, 2).value.fgcolor.rgb ==
        OC.getSeriesLine(c, 2).value.fill.fgcolor.rgb ==
        "FB7E34"
    @test (OC.getSeriesMarker(c, 2).symbol, OC.getSeriesMarker(c, 2).size) == (:diamond, 9)
    @test OC.getDataPointMarker(
        c, only(filter(p -> p.idx == 2, OC.getSeriesDataPoints(c, 2)))
    ).symbol === :x
    @test OC.getLabelFlag(c, 1, :value) &&
        OC.getLabelFlag(c, 1, :categoryName) &&
        !OC.getLabelFlag(c, 1, :percent)
    @test _label_text(c, 1, 4) == "peak"
    @test OC.getChartTitle(c) == "New title" &&
        OC.getAxisTitle(c, :x) == "Months" &&
        OC.getAxisTitle(c, :y) == "Y"
    @test OC.getChartTitleTextProps(c).paragraphs[1].props.defprops.size == 16
    @test OC.getLegendPos(c) === :b &&
        OC.getLegendOverlay(c) === false &&
        OC.getLegendEntryDeleted(c, 2) === true
    @test (
        OC.getAxisMin(c, :y),
        OC.getAxisMax(c, :y),
        OC.getAxisMajorUnit(c, :y),
        OC.getAxisMinorUnit(c, :y),
    ) == (0, 60, 10, 2)
    @test OC.getAxisMajorTickMark(c, :y) === :cross &&
        OC.getAxisMinorTickMark(c, :y) === :in
    @test OC.getAxisNumberFormatCode(c, :y) == "0.0" &&
        OC.getAxisNumberFormatLinked(c, :y) === false
    @test OC.getAxisCrosses(c, :x) === :min && OC.getAxisOrientation(c, :x) === :maxMin
    t = only(OC.getSeriesTrendlines(c, 1))
    @test (t.kind, t.name, t.order, t.disp_eq) == (:poly, "Fit", 2, true)
    e = only(OC.getSeriesErrorBars(c, 2))
    @test (e.direction, e.bar_type, e.value_type, e.value) == (:y, :both, :percent, 10.0)
    # the x axis: its title before its categories (ODF's order, which LibreOffice needs)
    text = OC._object_text(OC._frame(c))
    @test occursin(
        r"<chart:axis [^>]*primary-x[^>]*><chart:title\b.*?</chart:title><chart:categories"s,
        text,
    )
    # :inherit removes; deletes
    OC.setAxisMin(c, :y, :inherit)
    @test OC.getAxisMin(c, :y) === nothing
    OC.deleteSeriesTrendlines(c, 1)
    OC.deleteSeriesErrorBars(c, 2)
    @test isempty(OC.getSeriesTrendlines(c, 1)) && isempty(OC.getSeriesErrorBars(c, 2))
    OC.setLegendPos(c, :inherit)
    @test OC.getLegendPos(c) === :r
    # the dash's definition is in the object's styles.xml, and saved
    @test occursin("draw:name=\"odsfDashSysDash\"", xf.chartobjs[c.name].styles)
    mktempdir() do dir
        p = joinpath(dir, "s.ods")
        f = joinpath(dir, "s.fods")
        OpenDocumentSpreadsheets.writeods(p, xf)
        OpenDocumentSpreadsheets.writeods(f, xf)
        z = ZipArchives.ZipReader(read(p))
        @test occursin(
            "odsfDashSysDash", String(ZipArchives.zip_readentry(z, c.name * "/styles.xml"))
        )
        @test occursin(
            r"<office:styles><draw:stroke-dash draw:name=\"odsfDashSysDash\""s,
            read(f, String),
        )
        for path in (p, f)
            b = only(getCharts(readods(path)))
            @test OC.getSeriesLine(b, 1).value.dash === :sysDash
            @test OC.getAxisMajorUnit(b, :y) == 10
        end
    end
end

@testset "theme colours as LibreOffice resolves them" begin
    # LibreOffice's import of XLSX.jl's SchemeColors against the xlsx theme
    for (hex, tr, want) in [
        ("#4472c4", [:lumMod => 75.0], "#2f5597"),
        ("#4472c4", [:lumMod => 60.0, :lumOff => 40.0], "#8faadc"),
        ("#4472c4", [:tint => 40.0], "#cfd5e9"),
        ("#ed7d31", [:tint => 75.0], "#f1aa8f"),
        ("#4472c4", [:shade => 50.0], "#325490"),
        ("#ed7d31", [:shade => 75.0], "#d16e2b"),
        ("#4472c4", [:satMod => 50.0], "#647ba4"),
        ("#ed7d31", [:satMod => 150.0], "#ff7a1f"),
        ("#000000", [:lumMod => 50.0, :lumOff => 50.0], "#808080"),
    ]
        @test (tr, OC._apply_transforms(hex, tr)) == (tr, want)
    end
    @test OC.SchemeColor(:lt1) == OC.SchemeColor(:bg1) &&
        hash(OC.SchemeColor(:dk1)) == hash(OC.SchemeColor(:tx1))
    @test_throws OpenDocumentSpreadsheets.ODSError OC.SchemeColor(:accent9)
    xf, ws = _chart_data_sheet()
    c = OC.addChart(ws, :column; anchor="H2:O18")
    OC.addSeries(c, "B2:B7"; categories="A2:A7", color=OC.SchemeColor(:accent1; lumMod=75))
    OC.setSeriesFill(c, 1, OC.SchemeColor(:accent2; alpha=40))
    f = OC.getSeriesFill(c, 1).value
    @test f.fgcolor.kind === :srgb && f.fgcolor.rgb == "0369A3"             # a new document's theme, resolved
    @test occursin("draw:opacity=\"40%\"", OC._object_text(OC._frame(c)))
    @test !occursin("complex-color", OC._object_text(OC._frame(c)))          # LibreOffice keeps no theme reference
    @test_throws OpenDocumentSpreadsheets.ODSError OC.setChartTitleTextProp(
        c, :fill, OC.SchemeColor(:accent1; alpha=50)
    )
end

@testset "setters' refusals" begin
    E = OpenDocumentSpreadsheets.ODSError
    xf, c = _setters_chart()
    @test_throws E OC.setSeriesLineCompound(c, 1, :dbl)
    @test_throws E OC.setSeriesLineJoin(c, 1, :round)
    @test_throws E OC.setSeriesLineMiterLimit(c, 1, 8)
    @test_throws E OC.setMarkerFill(c, 2, "00FF00")
    @test_throws E OC.setMarkerLineColor(c, 2, "00FF00")
    @test_throws E OC.setMarkerLineWidth(c, 2, 1)
    @test_throws E OC.setLabelFlag(c, 1, :bubbleSize, true)
    @test_throws E OC.setAxisMinorUnit(c, :y, 3)                    # 3 doesn't divide 10
    @test_throws E OC.setChartTitleTextProp(c, :caps, :all)
    @test_throws E OC.setChartTitleTextProp(c, :kern, 12)
    @test_throws E OC.setChartTitleTextProp(c, :line, "FF0000")
    @test_throws E OC.setChartTitleText(c, OpenDocumentSpreadsheets.CellRef("A1"))
    @test_throws E OC.setSeriesFill(c, 1, :none)                    # a line series' one colour
    @test_throws E OC.setSeriesFill(c, 1, "FF0000"; gradient="00FF00")
    @test_throws E OC.setSeriesExplosion(c, 1, 10)                  # not a pie
    @test_throws E OC.setMarkerSize(c, 1, 0.4)                      # whole points, from 1
    @test_throws E OC.setMarkerSize(c, 1, OC._MAX_CHART_PT + 1)
    @test_throws E OC.setSeriesLineWidth(c, 1, OC._MAX_CHART_PT + 1)
    @test_throws E OC.setSeriesLineWidth(c, 1, -1)
    @test_throws E OC.setSeriesLineDash(c, 1, :wiggly)
    @test_throws E OC.setLegendPos(c, :tr; expansion=:wide)
    xf2, ws2 = _chart_data_sheet()
    col = OC.addChart(ws2, :column; anchor="H2:O18")
    OC.addSeries(col, "B2:B7"; categories="A2:A7")
    @test_throws E OC.setMarkerSymbol(col, 1, :circle)              # not a line series
    @test_throws E OC.setAxisMinorUnit(col, :y, 1)                  # no major unit
    @test_throws E OC.setAxisMajorUnit(col, :x, 1)                  # a category axis
    @test_throws E OC.addSeriesTrendline(col, 1, :poly)                   # no order
    @test_throws E OC.setSeriesErrorBars(col, 1; type=:fixed)           # no value
    # a file read for reading only can't be changed
    flat = readods(_ch("lo-charts-flat-cf.fods"))
    @test_throws E OC.setChartTitleText(first(getCharts(flat)), "x")
end

@testset "LibreOffice's own options" begin
    xf, ws = _chart_data_sheet()
    s = OC.addChart(ws, :stockVolumeOHLC; anchor="H2:O18")
    for col in ("E", "B", "D", "C", "B")
        OC.addSeries(s, "$(col)2:$(col)7"; categories="A2:A7")
    end
    @test_throws OpenDocumentSpreadsheets.ODSError OC.addSeries(s, "B2:B7")      # five series: volume, open, low, high, close
    text = OC._object_text(OC._frame(s))
    @test occursin("chart:japanese-candle-stick=\"true\"", text) &&
        occursin("chart:name=\"secondary-y\"", text)
    @test occursin(r"<chart:series [^>]*chart:class=\"chart:bar\"", text)
    # (an element without children is written `<x/>` once edited as a tree: XML.jl's writer)
    @test occursin(
        r"(?:</chart:series>|<chart:series [^>]*/>)<chart:stock-gain-marker [^>]*/><chart:stock-loss-marker [^>]*/><chart:stock-range-line [^>]*/><chart:wall"s,
        text,
    )
    @test OC.getChartTypes(s) == [:barChart, :stockChart]
    w = OC.addChart(
        ws,
        :line;
        anchor="H20:O36",
        data="A1:D7",
        seriesIn=:rows,
        interpolation=:stepStart,
        emptyCells=:zero,
        includeHidden=false,
        dataTable=true,
    )
    @test [x.values.ref for x in getChartSeries(w)] == [
        "Data.B2:D2", "Data.B3:D3", "Data.B4:D4", "Data.B5:D5", "Data.B6:D6", "Data.B7:D7"
    ]
    @test [x.name for x in getChartSeries(w)] == ["Jan", "Feb", "Mar", "Apr", "May", "Jun"]
    t = OC._object_text(OC._frame(w))
    @test occursin("chart:series-source=\"rows\"", t) &&
        occursin("chart:interpolation=\"step-start\"", t)
    @test occursin("chart:treat-empty-cells=\"use-zero\"", t) &&
        occursin("<loext:data-table/>", t)
    @test occursin(
        "table:cell-range-address=\"Data.A1:Data.D7\" chart:data-source-has-labels=\"both\"",
        t,
    )
    p = OC.addChart(ws, :pie; anchor="H40:O56", startAngle=45)
    OC.addSeries(p, "B2:B7"; categories="A2:A7")
    OC.setSeriesExplosion(p, 1, 15; point=2)
    @test occursin("chart:angle-offset=\"45\"", OC._object_text(OC._frame(p)))
    @test [d.idx for d in OC.getSeriesDataPoints(p, 1)] == collect(0:5)
    g = OC.addChart(ws, :column; anchor="H60:O76")
    OC.addSeries(g, "B2:B7")
    OC.addSeries(g, "C2:C7")
    OC.setSeriesFill(g, 1, "FF0000"; gradient="0000FF", gradientAngle=30)
    OC.setSeriesFill(g, 2, "00AA00"; hatch=:double, hatchAngle=45)
    @test OC.getSeriesFill(g, 1).value.kind === :gradient &&
        OC.getSeriesFill(g, 2).value.kind === :pattern
    for (pos, x, y) in
        ((:tr, true, false), (:tl, false, false), (:bl, false, true), (:br, true, true))
        OC.setLegendPos(g, pos)
        @test OC.getLegendPos(g) === pos
    end
    E = OpenDocumentSpreadsheets.ODSError
    @test_throws E OC.addChart(ws, :column; anchor="A1:B2", interpolation=:smooth)
    @test_throws E OC.addChart(ws, :line; anchor="A1:B2", startAngle=10)
    @test_throws E OC.addChart(ws, :column; anchor="A1:B2", sortByX=true)
    @test_throws E OC.addChart(ws, :stock; anchor="A1:B2", threeD=true)
    @test_throws E OC.addChart(ws, :bubble; anchor="A1:B2", data="A1:D7")
end

@testset "a file's chart, edited" begin
    xf = openods(_ch("lo-charts-ops-base.ods"); mode="rw")
    c = first(getCharts(xf))
    OC.setChartTitleText(c, "Edited")
    OC.setSeriesLineDash(c, 1, :dash)
    mktempdir() do dir
        p = joinpath(dir, "e.ods")
        OpenDocumentSpreadsheets.writeods(p, xf)
        b = first(getCharts(readods(p)))
        @test OC.getChartTitle(b) == "Edited"
        @test OC.getSeriesLine(b, 1).value.dash === :dash
        frames, orphans = chart_frames(p)
        @test isempty(orphans) && all(x -> x.parts && x.manifest, frames)
    end
end

@testset "LibreOffice keeps what the setters write" begin
    if lo_ok(LO_FIXTURE_MAJOR)
        xf, c = _setters_chart()
        # LibreOffice's options too, on a second sheet's charts
        ws = xf["Data"]
        s = OC.addChart(ws, :stockVolumeOHLC; anchor="H40:O56")
        for col in ("E", "B", "D", "C", "B")
            OC.addSeries(s, "$(col)2:$(col)7"; categories="A2:A7")
        end
        w = OC.addChart(
            ws,
            :line;
            anchor="H60:O76",
            data="A1:D7",
            seriesIn=:rows,
            interpolation=:bspline,
            emptyCells=:zero,
            dataTable=true,
        )
        OC.setLegendPos(w, :bl)
        g = OC.addChart(ws, :column; anchor="H80:O96")
        OC.addSeries(g, "B2:B7")
        OC.addSeries(g, "C2:C7")
        OC.setSeriesFill(g, 1, "FF0000"; gradient="0000FF", gradientAngle=30)
        OC.setSeriesFill(g, 2, "00AA00"; hatch=:double, hatchAngle=45)
        mine = getCharts(xf)
        mktempdir() do dir
            p = joinpath(dir, "s.ods")
            f = joinpath(dir, "sf.fods")
            OpenDocumentSpreadsheets.writeods(p, xf)
            OpenDocumentSpreadsheets.writeods(f, xf)
            out = joinpath(dir, "lo")
            lo_convert(
                [p, f], "ods"; outdir=out, profile=lo_profile_url(joinpath(dir, "profile"))
            )
            for path in (joinpath(out, "s.ods"), joinpath(out, "sf.ods"))
                back = getCharts(readods(path))
                @test length(back) == 4
                lo = back[1]
                for (k, g) in _SETTER_PROBES
                    @test (k, _n(g(c))) == (k, _n(g(lo)))
                end
                plot(x) = (d=OC._doc(x); OC._style(d, OC._plot_area(d)))
                @test getChartTypes(back[2]) == [:barChart, :stockChart]
                @test get(plot(back[2]), "chart:japanese-candle-stick", "") == "true"
                @test [x.values.ref for x in getChartSeries(back[2])] == [x.values.ref for x in getChartSeries(mine[2])]
                @test get(plot(back[3]), "chart:interpolation", "") == "b-spline" &&
                    get(plot(back[3]), "chart:series-source", "") == "rows"
                @test get(plot(back[3]), "chart:treat-empty-cells", "") == "use-zero"
                @test OC._first(OC._doc(back[3]).chart, "loext:data-table") !== nothing
                @test OC.getLegendPos(back[3]) === :bl
                @test [OC.getSeriesFill(back[4], i).value.kind for i in 1:2] == [:gradient, :pattern]
            end
        end
    end
end

@testset "a flat file's own charts, changed and deleted" begin
    xf = openods(_ch("lo-charts-flat-cf.fods"); mode="rw")
    cs = getCharts(xf)
    n = length(cs)
    a, b = cs[1], cs[2]
    OC.setChartTitleText(a, "Edited flat")
    OC.setSeriesLineDash(a, 1, :dash)
    OC.deleteChart(b)
    @test length(getCharts(xf)) == n - 1 &&
        OC.getChartTitle(getChart(xf, a.name)) == "Edited flat"
    @test getCharts(xf)[1].name == a.name
    insertRows(xf[a.sheet], 1)                                    # an operation after the change
    mktempdir() do dir
        p = joinpath(dir, "f.fods")
        writeods(p, xf)
        back = getCharts(readods(p))
        @test length(back) == n - 1
        @test OC.getChartTitle(back[1]) == "Edited flat" &&
            OC.getSeriesLine(back[1], 1).value.dash === :dash
        @test n == 2
        t = read(p, String)
        # the flat document itself, and its one chart left
        @test count("<office:document ", t) == n &&
            occursin("draw:name=\"odsfDashDash\"", t)
        if lo_ok(LO_FIXTURE_MAJOR)
            out = joinpath(dir, "lo")
            lo_convert(
                p, "ods"; outdir=out, profile=lo_profile_url(joinpath(dir, "profile"))
            )
            lo = getCharts(readods(joinpath(out, "f.ods")))
            @test length(lo) == n - 1
            @test OC.getChartTitle(lo[1]) == "Edited flat" &&
                OC.getSeriesLine(lo[1], 1).value.dash === :dash
        end
    end
end

@testset "setter fixes" begin
    E = OpenDocumentSpreadsheets.ODSError
    xf, ws = _chart_data_sheet()
    sc = OC.addChart(ws, :scatter; anchor="H2:O18")
    OC.addSeries(sc, "B2:B7"; categories="F2:F7", name_ref="B1")
    # x and y error bars together: setting one direction kept the other (it deleted both)
    OC.setSeriesErrorBars(sc, 1; type=:percent, value=10, direction=:y)
    OC.setSeriesErrorBars(sc, 1; type=:fixed, value=2, direction=:x)
    @test sort([e.direction for e in OC.getSeriesErrorBars(sc, 1)]) == [:x, :y]
    OC.setSeriesErrorBars(sc, 1; type=:fixed, value=3, direction=:x)          # replaces the x ones only
    @test length(OC.getSeriesErrorBars(sc, 1)) == 2
    OC.deleteSeriesErrorBars(sc, 1)
    @test isempty(OC.getSeriesErrorBars(sc, 1))
    # an indicator with children is deleted too
    o = OC._editable(sc)
    OC.setSeriesErrorBars(sc, 1; type=:percent, value=10)
    o.text = replace(
        o.text,
        r"(<chart:error-indicator\b[^>]*)/>" => s"\1><text:p/></chart:error-indicator>",
    )
    OC.deleteSeriesErrorBars(sc, 1)
    @test !occursin("chart:error-indicator", o.text)

    c = OC.addChart(ws, :line; anchor="H20:O36")
    OC.addSeries(c, "B2:B7"; categories="A2:A7")
    # removing the minimum while setting a maximum below it: no longer checked against the old minimum
    OC.setAxisMin(c, :y, 50)
    OC.setAxisScaling(c, :y; min=:inherit, max=20)
    @test OC.getAxisMin(c, :y) === nothing && OC.getAxisMax(c, :y) == 20
    @test_throws E OC.setAxisScaling(c, :y; min=30)                          # still checked against the kept maximum
    # each format call added a data style; the replaced one stayed
    nstyles(c) = length(
        collect(
            eachmatch(r"<number:[a-z-]+-style style:name=\"N1\d\d", OC._editable(c).text),
        ),
    )
    for code in ("0.0", "0.00", "0.0", "0.0", "0%")
        OC.setAxisNumberFormatCode(c, :y, code)
    end
    @test nstyles(c) == 1 && OC.getAxisNumberFormatCode(c, :y) == "0%"
    # a format of several sections: a data style per further section (N100P0, …), applied by condition
    OC.setAxisNumberFormatCode(c, :y, "0%;0%")
    @test OC.getAxisNumberFormatCode(c, :y) == "0%;0%"
    @test occursin(r"style:name=\"N10\dP0\"", OC._editable(c).text)
    OC.setAxisNumberFormatCode(c, :y, "0.0;[Red]-0.0;\"zero\"")
    @test OC.getAxisNumberFormatCode(c, :y) == "0.0;[Red]-0.0;\"zero\""
    OC.setAxisNumberFormatCode(c, :y, "0%")                                  # the others' styles go
    @test nstyles(c) == 1 && !occursin(r"style:name=\"N1\d\dP", OC._editable(c).text)
    # unchecked values
    @test_throws E OC.SchemeColor(:accent1; alpha=150)                     # was written as transparency -50
    @test_throws E OC.SchemeColor(:accent1; lumMod=NaN)
    @test_throws E OC.setLegendEntryDeleted(c, [1], :yes)                    # showed the entries
end

@testset "the missing halves" begin
    E = OpenDocumentSpreadsheets.ODSError
    xf, ws = _chart_data_sheet()
    pie = OC.addChart(ws, :pie; anchor="H2:O18")
    OC.addSeries(pie, "B2:B7"; categories="A2:A7")
    @test OC.getSeriesExplosion(pie, 1) === nothing
    OC.setSeriesExplosion(pie, 1, 10)
    OC.setSeriesExplosion(pie, 1, 25; point=3)
    ln = OC.addChart(ws, :line; anchor="H20:O36")
    OC.addSeries(ln, "B2:B7"; categories="A2:A7")
    OC.addSeries(ln, "C2:C7")
    @test (
        a=OC.getAxisLabelArrangement(ln, :x); (a.stagger, a.overlap) == (nothing, nothing)
    )   # addChart sets breakText
    OC.setAxisLabelArrangement(ln, :x; stagger=:even, overlap=true, breakText=false)
    @test OC.getAxisLogBase(ln, :y) === nothing
    OC.setAxisLogBase(ln, :y, 10)
    @test_throws E OC.setAxisLogBase(ln, :y, 2)                  # ODF stores base 10 only
    @test_throws E OC.setAxisLogBase(ln, :x, 10)                 # a category axis
    OC.setLabelFlag(ln, 1, :value, true)
    @test !OC.getLabelDeleted(ln, 1, 2)
    OC.setLabelDeleted(ln, 1, 2, true)
    check(p, l) = (
        @test OC.getSeriesExplosion(p, 1) == 10 &&
            OC.getSeriesExplosion(p, 1; point=3) == 25 &&
            OC.getSeriesExplosion(p, 1; point=2) == 10;
        @test OC.getAxisLabelArrangement(l, :x) ==
            (stagger=:even, overlap=true, breakText=false);
        @test OC.getAxisLogBase(l, :y) == 10;
        @test OC.getLabelDeleted(l, 1, 2) && !OC.getLabelDeleted(l, 1, 1)
    )
    check(pie, ln)
    dir = mktempdir()
    p = joinpath(dir, "halves.ods")
    writeods(p, xf)
    back = getCharts(readods(p))
    check(back[1], back[2])
    OC.setAxisLogBase(ln, :y, :inherit)
    @test OC.getAxisLogBase(ln, :y) === nothing
    # LibreOffice keeps them: its own save, read back
    if lo_ok(LO_FIXTURE_MAJOR)
        out = joinpath(dir, "lo")
        lo_convert(p, "ods"; outdir=out, profile=lo_profile_url(joinpath(dir, "profile")))
        lo = getCharts(readods(joinpath(out, "halves.ods")))
        @test length(lo) == 2
        check(lo[1], lo[2])
    end
end

@testset "axis formats of several sections" begin
    xf, ws = _chart_data_sheet()
    c = OC.addChart(ws, :bar; anchor="H2:O18")
    OC.addSeries(c, "B2:B7"; categories="A2:A7")
    OC.setAxisNumberFormatCode(c, :y, "0%;0%")
    dir = mktempdir()
    p = joinpath(dir, "sections.ods")
    writeods(p, xf)
    @test OC.getAxisNumberFormatCode(getCharts(readods(p))[1], :y) == "0%;0%"
    if lo_ok(LO_FIXTURE_MAJOR; what="the axis format oracle")          # LibreOffice keeps the sections
        lo_convert(
            p,
            "ods";
            outdir=joinpath(dir, "lo"),
            profile=lo_profile_url(joinpath(dir, "profile")),
        )
        @test OC.getAxisNumberFormatCode(
            getCharts(readods(joinpath(dir, "lo", "sections.ods")))[1], :y
        ) == "0%;0%"
    end
end

@testset "the setters no other test calls" begin
    xf, ws = _chart_data_sheet()
    b = OC.addChart(ws, :column; anchor="H2:O18", title="T")
    OC.addSeries(b, "B2:B7"; categories="A2:A7", name_ref="B1")
    OC.addSeries(b, "C2:C7"; name_ref="C1")
    g = OC.getChartGroups(b)[1]
    @test OC.getGroupOverlap(b, g) === nothing &&
        OC.getLegendOverlay(b) === false &&
        OC.getAxisCrossesAt(b, :x) === nothing
    @test OC.getAxisNumberFormatLinked(b, :y) === true
    OC.setGroupOverlap(b, g, 40)
    OC.setGroupLabelTextProp(b, g, :bold, true)
    OC.setLegendOverlay(b, true)
    OC.setLegendTextProp(b, :italic, true)
    OC.setChartSpaceTextProp(b, :size, 12)          # set on the series' labels, as documented
    OC.setAxisCrossesAt(b, :x, 5)
    OC.setAxisNumberFormatLinked(b, :y, false)
    l = OC.addChart(ws, :line; anchor="H20:O36")
    OC.addSeries(l, "B2:B7"; categories="A2:A7")
    OC.setSeriesLineColor(l, 1, "FF0000")
    OC.setSeriesLineWidth(l, 1, 3)
    OC.setSeriesLineCap(l, 1, :sq)
    defprops(t) = t.paragraphs[1].props.defprops
    function check(b, l)
        g = OC.getChartGroups(b)[1]
        @test OC.getGroupOverlap(b, g) == 40
        @test defprops(OC.getGroupLabelTextProps(b, g)).bold === true
        @test OC.getLegendOverlay(b) === true
        @test defprops(OC.getLegendTextProps(b)).italic === true
        @test [OC.getLabelTextProp(b, i, :size).value for i in 1:2] == [12, 12]
        @test OC.getAxisCrossesAt(b, :x) == 5
        @test OC.getAxisNumberFormatLinked(b, :y) === false
        v = OC.getSeriesLine(l, 1).value
        @test (v.fill.fgcolor.rgb, v.width, v.cap) == ("FF0000", 3.0, :sq)
        return nothing
    end
    check(b, l)
    dir = mktempdir()
    p = writeods(joinpath(dir, "more.ods"), xf)
    back = getCharts(readods(p))
    check(back[1], back[2])
    if lo_ok(LO_FIXTURE_MAJOR; what="the chart setters oracle")
        lo_convert(
            p,
            "ods";
            outdir=joinpath(dir, "lo"),
            profile=lo_profile_url(joinpath(dir, "profile")),
        )
        lo = getCharts(readods(joinpath(dir, "lo", "more.ods")))
        @test length(lo) == 2
        check(lo[1], lo[2])
    end
end

@testset "LibreOffice's ranges: line widths, marker sizes, gap widths" begin
    E = OpenDocumentSpreadsheets.ODSError
    xf, c = _setters_chart()
    OC.setSeriesLineWidth(c, 1, 2000)                             # past DrawingML's 1584 pt
    OC.setMarkerSize(c, 2, 100)                                   # past DrawingML's 72 pt
    OC.setMarkerSize(c, 1, 1)
    b = OC.addChart(xf["Data"], :column; anchor="H40:O56")
    OC.addSeries(b, "B2:B7")
    g = OC.getChartGroups(b)[1]
    OC.setGroupGapWidth(b, g, 600)                                # LibreOffice draws 0 to 600 %
    @test_throws E OC.setGroupGapWidth(b, g, 601)
    @test_throws E OC.setGroupGapWidth(b, g, -1)
    # widths are kept in cm to 1/100 mm, so 2000 pt reads back as 2000.01
    probe(c, b) = (
        round(OC.getSeriesLine(c, 1).value.width; digits=1),
        OC.getSeriesMarker(c, 2).size,
        OC.getSeriesMarker(c, 1).size,
        OC.getGroupGapWidth(b, OC.getChartGroups(b)[1]),
    )
    @test probe(c, b) == (2000.0, 100, 1, 600)
    if lo_ok(LO_FIXTURE_MAJOR; what="the chart ranges oracle")
        mktempdir() do dir
            p = joinpath(dir, "r.ods")
            OpenDocumentSpreadsheets.writeods(p, xf)
            lo_convert(
                p,
                "ods";
                outdir=joinpath(dir, "lo"),
                profile=lo_profile_url(joinpath(dir, "profile")),
            )
            back = getCharts(readods(joinpath(dir, "lo", "r.ods")))       # in the order they were added
            @test length(back) == 2
            @test probe(back[1], back[2]) == probe(c, b)
        end
    end
end

@testset "trendlines, error bars and explosion where LibreOffice draws them" begin
    E = OpenDocumentSpreadsheets.ODSError
    xf, ws = _chart_data_sheet()
    at = Ref(0)
    function mk(kind; n=1, threeD=false)
        at[] += 20
        c = OC.addChart(ws, kind; anchor="H$(at[]):O$(at[] + 16)", threeD)
        if kind in (:scatter, :bubble, :pie, :doughnut)
            _add_kind_series!(c, kind)
        else
            foreach(
                k -> OC.addSeries(c, "$("BCD"[k])2:$("BCD"[k])7"; categories="A2:A7"), 1:n
            )
        end
        return c
    end
    # trendlines: column, bar, line, area and scatter charts that aren't stacked or 3-D
    for kind in (:column, :bar, :line, :lineMarkers, :area, :scatter)
        @test length(OC.getSeriesTrendlines(OC.addSeriesTrendline(mk(kind), 1), 1)) == 1
    end
    for (kind, kw) in (
        (:stackedColumn, (n=2,)),
        (:percentStackedColumn, (n=2,)),
        (:stackedLine, (n=2,)),
        (:percentStackedArea, (n=2,)),
        (:pie, ()),
        (:doughnut, ()),
        (:radar, ()),
        (:filledRadar, ()),
        (:bubble, ()),
        (:column, (threeD=true,)),
        (:line, (threeD=true,)),
    )
        c = mk(kind; kw...)
        @test_throws E OC.addSeriesTrendline(c, 1)
        @test isempty(OC.getSeriesTrendlines(c, 1))
    end
    st = OC.addChart(ws, :stock; anchor="Q2:X18")
    foreach(col -> OC.addSeries(st, "$(col)2:$(col)7"; categories="A2:A7"), "BCD")
    @test_throws E OC.addSeriesTrendline(st, 1)
    # error bars: those charts, stacked or not, but not percent-stacked; `:x` on scatter only
    for (kind, kw) in (
        (:column, ()),
        (:stackedColumn, (n=2,)),
        (:stackedArea, (n=2,)),
        (:line, ()),
        (:scatter, ()),
    )
        @test length(
            OC.getSeriesErrorBars(
                OC.setSeriesErrorBars(mk(kind; kw...), 1; type=:percent, value=5), 1
            ),
        ) == 1
    end
    for (kind, kw) in (
        (:percentStackedColumn, (n=2,)),
        (:pie, ()),
        (:doughnut, ()),
        (:radar, ()),
        (:filledRadar, ()),
        (:bubble, ()),
        (:column, (threeD=true,)),
    )
        @test_throws E OC.setSeriesErrorBars(mk(kind; kw...), 1; type=:percent, value=5)
    end
    @test_throws E OC.setSeriesErrorBars(st, 1; type=:percent, value=5)          # LibreOffice wouldn't save the file
    @test_throws E OC.setSeriesErrorBars(mk(:line), 1; type=:fixed, value=1, direction=:x)
    # the arguments that don't apply, as XLSX.jl refuses them
    c = mk(:line)
    for f in (
        () -> OC.addSeriesTrendline(c, 1; order=2),
        () -> OC.addSeriesTrendline(c, 1; period=2),
        () -> OC.addSeriesTrendline(c, 1, :log; intercept=1),
        () -> OC.addSeriesTrendline(c, 1, :power; intercept=1),
        () -> OC.addSeriesTrendline(c, 1, :movingAvg; period=2, forward=1),
        () -> OC.addSeriesTrendline(c, 1, :movingAvg; period=2, intercept=1),
        () -> OC.addSeriesTrendline(c, 1, :movingAvg; period=2, displayRSquared=true),
        () -> OC.addSeriesTrendline(c, 1, :movingAvg; period=6),                # 6 points: LibreOffice draws nothing
        () -> OC.addSeriesTrendline(c, 1; forward=-1),
        () -> OC.addSeriesTrendline(c, 1; backward=Inf),
        () -> OC.addSeriesTrendline(c, 1; intercept=NaN),
        () -> OC.setSeriesErrorBars(c, 1; type=:fixed, value=-3),
        () -> OC.setSeriesErrorBars(c, 1; type=:stdDev, value=true),
        () -> OC.setSeriesErrorBars(c, 1; type=:percent, value=5, plus="C2:C7"),
    )
        @test_throws E f()
    end
    @test isempty(OC.getSeriesTrendlines(c, 1)) && isempty(OC.getSeriesErrorBars(c, 1))
    OC.addSeriesTrendline(c, 1, :movingAvg; period=5, name="avg")
    OC.addSeriesTrendline(c, 1; forward=1, backward=2, intercept=0)        # more than Excel's 0.5 back: LibreOffice draws it
    t = OC.getSeriesTrendlines(c, 1)
    @test [(x.kind, x.period, x.name) for x in t] == [(:movingAvg, 5, "avg"), (:linear, nothing, nothing)]
    @test (t[2].forward, t[2].backward, t[2].intercept) == (1.0, 2.0, 0.0)
    # a new trendline: dotted, in its series' colour, 1.5 pt
    look(c, i=1) = (
        l=OC.getTrendlineShapeProps(c, OC.getSeriesTrendlines(c, i)[end]).line;
        (l.fill.fgcolor.rgb, l.dash, round(l.width; digits=2))
    )
    col = mk(:column)
    OC.setSeriesFill(col, 1, "AA3300")
    OC.addSeriesTrendline(col, 1)
    sc = mk(:scatter)
    OC.setSeriesLine(sc, 1; color="00AA00")
    OC.addSeriesTrendline(sc, 1)
    ln = mk(:line; n=2)
    OC.addSeriesTrendline(ln, 2)
    @test look(col) == ("AA3300", :sysDot, 1.5) && look(sc) == ("00AA00", :sysDot, 1.5)
    @test look(ln, 2)[1] == uppercase(lstrip(OC._PALETTE[2], '#'))
    # explosion: 0 to 400 or :inherit; a series' clears its points' own
    p = mk(:pie)
    OC.setSeriesExplosion(p, 1, 50; point=2)
    OC.setSeriesExplosion(p, 1, 25; point=4)
    @test (OC.getSeriesExplosion(p, 1), OC.getSeriesExplosion(p, 1; point=2)) ==
        (nothing, 50)
    OC.setSeriesExplosion(p, 1, 400)
    @test [OC.getSeriesExplosion(p, 1; point=k) for k in 1:6] == fill(400, 6)
    OC.setSeriesExplosion(p, 1, 60; point=3)
    OC.setSeriesExplosion(p, 1, :inherit; point=3)
    @test OC.getSeriesExplosion(p, 1; point=3) == 400
    d = mk(:doughnut)
    OC.setSeriesExplosion(d, 1, 30)
    OC.setSeriesExplosion(d, 1, :inherit)
    @test OC.getSeriesExplosion(d, 1) === nothing
    @test_throws E OC.setSeriesExplosion(p, 1, 401)
    @test_throws E OC.setSeriesExplosion(p, 1, -1)
    @test_throws E OC.setSeriesExplosion(p, 1, :none)
    @test_throws E OC.setSeriesExplosion(mk(:column), 1, 10)
    # LibreOffice keeps all of it
    if lo_ok(LO_FIXTURE_MAJOR; what="trendlines, error bars and explosion")
        mktempdir() do dir
            path = joinpath(dir, "p3.ods")
            OpenDocumentSpreadsheets.writeods(path, xf)
            lo_convert(
                path,
                "ods";
                outdir=joinpath(dir, "lo"),
                profile=lo_profile_url(joinpath(dir, "profile")),
            )
            seen(x) = [
                (
                    OC.getChartKind(c),
                    [
                        (
                            repr.(
                                getfield.(OC.getSeriesTrendlines(c, i), Ref(f)) for
                                f in (
                                    :kind,
                                    :name,
                                    :order,
                                    :period,
                                    :forward,
                                    :backward,
                                    :intercept,
                                )
                            )...,
                            [
                                (e.direction, e.bar_type, e.value_type, e.value) for
                                e in OC.getSeriesErrorBars(c, i)
                            ],
                            if OC.getChartKind(c) in (:pie, :doughnut)
                                [OC.getSeriesExplosion(c, i; point=k) for k in 1:6]
                            else
                                nothing
                            end,
                        ) for i in 1:OC.getChartSeriesCount(c)
                    ],
                ) for c in getCharts(x)
            ]
            ours, theirs = seen(readods(path)), seen(readods(joinpath(dir, "lo", "p3.ods")))
            @test length(ours) == length(theirs)
            for (a, b) in zip(ours, theirs)
                @test a == b
            end
            lk(f) = [
                look(c) for c in getCharts(readods(f)) if any(
                    i -> !isempty(OC.getSeriesTrendlines(c, i)),
                    1:OC.getChartSeriesCount(c),
                ) && !isempty(OC.getSeriesTrendlines(c, 1))
            ]
            @test lk(path) == lk(joinpath(dir, "lo", "p3.ods"))
        end
    end
end

@testset "setters: every value of each option" begin
    xf, ws = _chart_data_sheet()
    c = OC.addChart(ws, :lineMarkers; anchor="H2:O18", title="T")
    OC.addSeries(c, "B2:B7"; name_ref="B1")
    OC.addSeries(c, "C2:C7"; name_ref="C1")

    # text properties, each read back, then removed
    title() = OC.getChartTitleTextProps(c).paragraphs[1].props.defprops
    for (field, v, want) in (
        (:under, true, "sng"),
        (:under, false, "none"),
        (:under, :none, "none"),
        (:under, :dbl, "dbl"),
        (:strike, true, "sngStrike"),
        (:strike, false, "noStrike"),
        (:strike, :none, "noStrike"),
        (:strike, :dblStrike, "dblStrike"),
        (:strike, :double, "dblStrike"),
    )
        OC.setChartTitleTextProp(c, field, v)
        @test string(getfield(title(), field)) == want
    end
    content() = String(
        OpenDocumentSpreadsheets.read_xml(
            OpenDocumentSpreadsheets.open_container(
                writeods(joinpath(mktempdir(), "t.fods"), xf)
            ),
            :content,
        ),
    )
    for (field, v) in ((:baseline, 0.3), (:spacing, 2), (:ea, "MS Mincho"), (:cs, "Arial"))
        key = Dict(
            :baseline => "style:text-position",
            :spacing => "fo:letter-spacing",
            :ea => "style:font-family-asian",
            :cs => "style:font-family-complex",
        )[field]
        has() = occursin(key, content())
        OC.setChartTitleTextProp(c, field, v)
        @test (field, has()) == (field, true)
        OC.setChartTitleTextProp(c, field, :inherit)
        @test (field, has()) == (field, false)
    end

    # lines by a word
    OC.setSeriesLine(c, 1; color="FF0000", width=2)
    OC.setSeriesLine(c, 1, :none)
    @test OC.getSeriesLine(c, 1).value.fill.kind === :none
    OC.setSeriesLine(c, 1, :inherit)
    @test OC.getSeriesLine(c, 1).value === nothing
    OC.setPlotAreaLine(c; color="FF0000", width=3)
    @test OC.getPlotAreaShapeProps(c).line.fill.fgcolor.rgb == "FF0000"
    OC.setPlotAreaLine(c, :inherit)
    @test OC.getPlotAreaShapeProps(c).line.fill === nothing
    OC.setAxisLine(c, :y; color="FF0000")
    @test OC.getAxisShapeProps(c, :y).line.fill.fgcolor.rgb == "FF0000"
    OC.setAxisLine(c, :y, :inherit)
    @test OC.getAxisShapeProps(c, :y).line.fill === nothing
    @test_throws OpenDocumentSpreadsheets.ODSError OC.setSeriesLine(c, 1, :bad)
    @test_throws OpenDocumentSpreadsheets.ODSError OC.setPlotAreaLine(c, :bad)
    @test_throws OpenDocumentSpreadsheets.ODSError OC.setAxisLine(c, :y, :bad)
    @test_throws OpenDocumentSpreadsheets.ODSError OC.setLegendPos(c, :r; expansion=:bad)

    # the value and percentage flags share one attribute
    flags() = (OC.getLabelFlag(c, 1, :value), OC.getLabelFlag(c, 1, :percent))
    OC.setLabelFlag(c, 1, :percent, true)
    @test flags() == (false, true)
    OC.setLabelFlag(c, 1, :value, true)
    @test flags() == (true, true)
    OC.setLabelFlag(c, 1, :percent, false)
    @test flags() == (true, false)
    @test OC.getLabelFlag(c, 1, :bubbleSize) === nothing        # LibreOffice has no such label
    OC.setLabelDeleted(c, 1, 2, true)
    @test OC.getSeriesDataLabel(c, 1, 2).delete === true
    OC.setLabelDeleted(c, 1, 2, false)
    @test (l=OC.getSeriesDataLabel(c, 1, 2); l === nothing || l.delete !== true)

    # axes
    OC.setAxisOrientation(c, :y, :maxMin)
    OC.setAxisOrientation(c, :y, :minMax)
    @test OC.getAxisOrientation(c, :y) === :minMax
    OC.setAxisMax(c, :y, 50)
    OC.setAxisScaling(c, :y; min=60, max=:inherit)     # allowed: the maximum it is above goes
    @test (OC.getAxisMin(c, :y), OC.getAxisMax(c, :y)) == (60.0, nothing)
    OC.setAxisCrosses(c, :x, :autoZero)
    @test OC.getAxisCrosses(c, :x) === :autoZero
    OC.setAxisCrosses(c, :x, :inherit)
    @test OC.getAxisCrosses(c, :x) === nothing
    OC.setAxisMajorUnit(c, :y, 5)
    OC.setAxisMajorUnit(c, :y, :inherit)
    @test OC.getAxisMajorUnit(c, :y) === nothing
    for (pos, want) in (
        (:high, :high),
        (:low, :low),
        (:nextTo, :nextTo),
        (:none, :none),
        (:inherit, :nextTo),
    )
        OC.setAxisTickLabelPos(c, :y, pos)
        @test OC.getAxisTickLabelPos(c, :y) === want
    end
    for (m, want) in ((:inside, :in), (:outside, :out), (:cross, :cross), (:none, :none))
        OC.setAxisMajorTickMark(c, :y, m)
        @test OC.getAxisMajorTickMark(c, :y) === want
    end
    for s in (:odd, :even, :none)
        OC.setAxisLabelArrangement(c, :x; stagger=s)
        @test OC.getAxisLabelArrangement(c, :x).stagger === s
    end
    @test [length(OC.getChartAxes(c, r)) for r in (:category, :value, :date, :series)] == [1, 1, 0, 0]

    # a title partly formatted, and a marker LibreOffice chooses
    plain, bold = OC.DrawingRun("plain "),
    OC.DrawingRun("bold"; props=OC.DrawingRunProps(; bold=true))
    OC.setChartTitleText(c, OC.DrawingText(OC.DrawingParagraph(plain, bold)))
    @test OC.getChartTitle(c) == "plain bold"
    @test [r.text for r in OC.getChartTitleText(c).paragraphs[1].runs] == ["plain ", "bold"]
    OC.setMarker(c, 1; symbol=:auto)
    @test OC.getSeriesMarker(c, 1).symbol === :auto
    @test_throws "no layout flag `:meanLine`" OC.setSeriesLayoutFlag(c, 1, :meanLine, true)
    # all of it survives a save
    back = only(getCharts(readods(writeods(joinpath(mktempdir(), "all.ods"), xf))))
    @test OC.getChartTitle(back) == "plain bold" &&
        OC.getSeriesMarker(back, 1).symbol === :auto
    @test OC.getAxisMin(back, :y) == 60 &&
        OC.getAxisLabelArrangement(back, :x).stagger === :none
end

@testset "luminance changes keep the hue, all round the circle" begin
    for rgb in (
        [255, 0, 0],
        [255, 128, 0],
        [128, 255, 0],
        [0, 255, 0],
        [0, 255, 128],
        [0, 128, 255],
        [0, 0, 255],
        [128, 0, 255],
        [255, 0, 128],
        [90, 90, 90],
    )
        @test OC._from_hsl(OC._hsl(rgb)...) == rgb
    end
end
