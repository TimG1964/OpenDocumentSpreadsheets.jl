# Chart handles after the sheets change, functions given the wrong type of chart, series names, and the
# colour of a new series. Uses `OC` and `_chart_data_sheet` from the files before.

@testset "a handle follows its chart" begin
    xf, ws = _chart_data_sheet()
    c = OC.addChart(ws, :scatter; anchor="H2:O18")
    OC.addSeries(c, "B2:B7"; categories="F2:F7")
    h = OC.addChart(ws, :histogram; anchor="H20:O36")
    @test (c.sheet, c.from, c.to) == ("Data", "H2", "O18")
    insertRows(ws, 1; count=2)
    renamesheet!(ws, "It's new")
    for (x, r) in ((c, 4), (h, 22))
        y = OC.getChart(xf, x.name)
        @test (x.sheet, x.from, x.to) ==
            (y.sheet, y.from, y.to) ==
            ("It's new", "H$r", "O$(r + 16)")
    end
    @test sprint(show, c) == "Chart(\"Object 1\" on \"It's new\" at H4:O20)"
    @test startswith(
        sprint(show, MIME("text/plain"), c),
        "Chart \"Object 1\" on sheet \"It's new\" at H4:O20",
    )
    # references without a sheet are to the chart's sheet as it is called now
    OC.addSeries(c, "C4:C9"; categories="F4:F9", name_ref="C3")
    s = OC.getChartSeries(c)[2]
    @test s.name == "South" &&
        s.values.data == 40 .- 3 .* (1:6) &&
        s.categories.data == 1.5 .* (1:6)
    OC.setSeriesErrorBars(c, 2; type=:range, plus="E4:E9")
    @test occursin(
        "It''s new", replace(OC._object_text(OC._frame(c)), "&apos;" => "'", "&#39;" => "'")
    )
    @test !occursin("Data.", OC._object_text(OC._frame(c)))
    OC.addSeries(h, "B4:B9"; name_ref="B3")
    @test OC.getSeriesName(h, 1) == "North" &&
        length(OC.getChartSeries(h)[1].values.data) == 6
    # saved and read again
    p = joinpath(mktempdir(), "handles.ods")
    writeods(p, xf)
    b = OC.getCharts(readods(p))
    @test [(x.sheet, x.from, x.to) for x in b] == [(x.sheet, x.from, x.to) for x in (c, h)]
    # a chart deleted since: where it was made
    OC.deleteChart(c)
    @test (c.sheet, c.from, c.to) == ("Data", "H2", "O18")
    @test_throws OpenDocumentSpreadsheets.ODSError OC.getChartTitle(c)
    @test sprint(show, c) == "Chart(\"Object 1\" on \"Data\" at H2:O18)"
end

@testset "a function given the wrong type of chart" begin
    E = OpenDocumentSpreadsheets.ODSError
    xf, ws = _chart_data_sheet()
    c = OC.addSeries(OC.addChart(ws, :column; anchor="H2:O18"), "B2:B7")
    h = OC.addSeries(OC.addChart(ws, :histogram; anchor="H20:O36"), "B2:B7")
    msg(f) =
        try
            f()
            ""
        catch e
            e isa E ? sprint(showerror, e) : string("not an ODSError: ", typeof(e))
        end
    for (f, use) in (
        (() -> OC.getLabelPosition(c, 1), "getDataLabelPosition"),
        (() -> OC.getChartAxisIds(c), "getChartAxes"),
        (() -> OC.getSeriesAxisIds(c, 1), "getSeriesAxes"),
        (() -> OC.getSeriesData(c, 1), "getChartSeries"),
        (() -> OC.getChartDataBlocks(c), "getChartSeries"),
    )
        @test occursin(
            "is for histograms, and chart `Object 1` isn't one. Use `$use` instead.", msg(f)
        )
    end
    @test endswith(msg(() -> OC.setSeriesBinning(c, 1; binSize=2)), "isn't one.")     # with keywords
    @test occursin("no waterfall chart", msg(() -> OC.setSeriesSubtotals(c, 1, [1])))
    @test occursin("no waterfall chart", msg(() -> OC.setSeriesSubtotals(h, 1, [1])))
    # every public function that takes a chart has a method for both types
    for n in names(OC; all=true)
        (startswith(string(n), '_') || !Base.isidentifier(n) || !isdefined(OC, n)) &&
            continue
        f = getfield(OC, n)
        f isa Function && parentmodule(f) === OC || continue
        @test (n, OC._takes(f, OC.Chart)) == (n, OC._takes(f, OC.ChartEx))
    end
end

@testset "series names on every chart" begin
    E = OpenDocumentSpreadsheets.ODSError
    xf, ws = _chart_data_sheet()
    addsheet!(xf, "My sheet")["A1"] = "Elsewhere"
    for (k, kind) in enumerate((
        :column, :line, :pie, :scatter, :bubble, :radar, :stock, :combo, :histogram
    ))
        c = OC.addChart(ws, kind; anchor="H$(20k):O$(20k + 15)")
        kw = if kind === :bubble
            (; categories="F2:F7", bubble_sizes="E2:E7")
        elseif kind === :combo
            (; group=:column)
        else
            (;)
        end
        OC.addSeries(c, "B2:B7"; kw...)
        @test (kind, OC.getChartSeriesCount(c)) == (kind, 1)
        @test (kind, OC.getSeriesName(c, 1), OC.getSeriesNameRange(c, 1)) ==
            (kind, nothing, nothing)
        @test OC.setSeriesName(c, 1, "B1") === c                    # a string is text
        @test (kind, OC.getSeriesName(c, 1), OC.getSeriesNameRange(c, 1)) ==
            (kind, "B1", nothing)
        OC.setSeriesName(c, 1, OpenDocumentSpreadsheets.CellRef("B1"))
        @test (kind, OC.getSeriesName(c, 1), string(OC.getSeriesNameRange(c, 1))) ==
            (kind, "North", "Data.B1")
        OC.setSeriesName(c, 1, OpenDocumentSpreadsheets.SheetCellRef("'My sheet'.A1"))
        @test (kind, OC.getSeriesName(c, 1), OC.getSeriesNameRange(c, 1).sheet) ==
            (kind, "Elsewhere", "My sheet")
        OC.setSeriesName(c, 1, "say \"hi\" & <go>")
        @test (kind, OC.getSeriesName(c, 1), OC.getSeriesNameRange(c, 1)) ==
            (kind, "say \"hi\" & <go>", nothing)
        for i in (0, 2)
            @test_throws E OC.setSeriesName(c, i, "x")
            @test_throws E OC.getSeriesName(c, i)
            @test_throws E OC.getSeriesNameRange(c, i)
        end
        @test_throws E OC.setSeriesName(c, 1, "x"; pareto=true)
    end
end

@testset "a logarithmic axis' bounds" begin
    E = OpenDocumentSpreadsheets.ODSError
    xf, ws = _chart_data_sheet()
    c = OC.addSeries(OC.addChart(ws, :line; anchor="H2:O18"), "B2:B7"; categories="A2:A7")
    scale() = (OC.getAxisLogBase(c, :y), OC.getAxisMin(c, :y), OC.getAxisMax(c, :y))
    OC.setAxisMin(c, :y, 0)
    @test_throws E OC.setAxisLogBase(c, :y, 10)
    @test scale() == (nothing, 0, nothing)                          # a refused call changes nothing
    OC.setAxisScaling(c, :y; logBase=10, min=1, max=100)
    @test scale() == (10, 1, 100)
    @test_throws E OC.setAxisMin(c, :y, 0)
    @test_throws E OC.setAxisScaling(c, :y; min=-2, max=-1)
    @test_throws E OC.setAxisScaling(c, :y; logBase=2)
    @test_throws E OC.setAxisScaling(c, :x; logBase=10)
    @test scale() == (10, 1, 100)
    OC.setAxisScaling(c, :y; min=:inherit)
    @test scale() == (10, nothing, 100)
    OC.setAxisScaling(c, :y; logBase=:inherit, min=-5)          # linear again: any bound
    @test scale() == (nothing, -5, 100)
    OC.setAxisLogBase(c, :x, :inherit)                              # on any axis
end

@testset "a new series' colour" begin
    xf, ws = _chart_data_sheet()
    P = OC._PALETTE
    for kind in (:column, :line, :area, :scatter)
        c = OC.addChart(ws, kind; anchor="H2:O18")
        add(; kw...) = OC.addSeries(
            c, "B2:B7"; categories=kind === :scatter ? "F2:F7" : "A2:A7", kw...
        )
        color(i) = lowercase(
            something(
                OC._style_attr(
                    OC._editable(c),
                    OC._tget(
                        OC._editable(c),
                        OC._series_start(OC._editable(c), i),
                        "chart:style-name",
                    ),
                    "draw:fill-color",
                ),
                "",
            ),
        )
        add(color=P[2])
        add()                                    # its place's colour is taken: the first free
        @test (kind, color(2)) == (kind, P[1])
        add()
        @test (kind, color(3)) == (kind, P[3])                      # its place's
        add(color="1F4E79")
        add()
        @test (kind, color(5)) == (kind, P[5])
    end
    c = OC.addChart(ws, :column; anchor="H2:O18")
    foreach(_ -> OC.addSeries(c, "B2:B7"), 1:14)                    # more than there are: they start again
    o = OC._editable(c)
    @test [
        OC._style_attr(o, OC._tget(o, p, "chart:style-name"), "draw:fill-color") for
        p in OC._tall(o, "chart:series")
    ] == [P; P[1:2]]
end
