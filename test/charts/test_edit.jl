# Changing charts already made: series' cells, deleting series, moving charts, fills, label positions,
# a pie's legend entries and the copy of the data LibreOffice keeps, read back, saved, and through LibreOffice. Uses `OC`, `_chart_data_sheet` and the
# LibreOffice helpers from the files before.

const _EE = OpenDocumentSpreadsheets.ODSError

@testset "setSeriesRange" begin
    xf, ws = _chart_data_sheet()
    c = OC.addChart(ws, :column; anchor="H2:O18")
    OC.addSeries(c, "B2:B4"; categories="A2:A4", name_ref="B1")
    OC.setSeriesFill(c, 1, "FF0000")
    OC.setSeriesRange(c, 1; values="B2:B7", categories="A2:A7")
    s = only(OC.getChartSeries(c))
    @test s.values.ref == "Data.B2:B7" &&
        s.categories.data == ["Jan", "Feb", "Mar", "Apr", "May", "Jun"]
    @test s.name == "North" && OC.getSeriesFill(c, 1).value.fgcolor.rgb == "FF0000"      # name and look kept
    OC.setSeriesRange(c, 1; values="Data!C2:C7")
    @test only(OC.getChartSeries(c)).values.ref == "Data.C2:C7"
    @test_throws _EE OC.setSeriesRange(c, 1)
    @test_throws _EE OC.setSeriesRange(c, 1; bubble_sizes="E2:E7")
    @test_throws _EE OC.setSeriesRange(c, 2; values="B2:B7")
    @test_throws _EE OC.setSeriesRange(c, 1; values="not a range")
    # XY: x values shared by the series after keep theirs
    s = OC.addChart(ws, :scatter; anchor="H20:O36")
    OC.addSeries(s, "B2:B7"; categories="F2:F7")
    OC.addSeries(s, "C2:C7")
    OC.setSeriesRange(s, 1; categories="E2:E7")
    xs = [x.categories.data for x in OC.getChartSeries(s)]
    @test xs[1] == collect(1:6) && xs[2] == 1.5 .* (1:6)
    # bubble: y values, x values and sizes
    b = OC.addChart(ws, :bubble; anchor="H40:O56")
    OC.addSeries(b, "B2:B7"; categories="F2:F7", bubble_sizes="E2:E7")
    OC.setSeriesRange(b, 1; values="C2:C7", bubble_sizes="D2:D7")
    x = only(OC.getChartSeries(b))
    @test (x.values.ref, x.categories.ref, x.bubble_sizes.ref) ==
        ("Data.C2:C7", "Data.F2:F7", "Data.D2:D7")
    # a pie: its points coloured, the new ones too, and its categories kept (they were lost)
    p = OC.addChart(ws, :pie; anchor="H60:O76")
    OC.addSeries(p, "B2:B4"; categories="A2:A4")
    @test only(OC.getChartSeries(p)).categories.data == ["Jan", "Feb", "Mar"]
    OC.setSeriesRange(p, 1; values="B2:B7", categories="A2:A7")
    @test length(OC.getSeriesDataPoints(p, 1)) == 6
    @test [
        OC.getDataPointShapeProps(p, d).fill.fgcolor.rgb for
        d in OC.getSeriesDataPoints(p, 1)
    ] == [uppercase(c[2:end]) for c in OC._PALETTE[1:6]]
    @test only(OC.getChartSeries(p)).categories.data ==
        ["Jan", "Feb", "Mar", "Apr", "May", "Jun"]
    # a histogram: values only
    h = OC.addChartEx(ws, :histogram, "B2:B4"; anchor="H80:O96")
    OC.setSeriesRange(h, 1; values="C2:C7")
    @test only(OC.getChartSeries(h)).values.ref == "Data.C2:C7"
    @test_throws _EE OC.setSeriesRange(h, 1; categories="A2:A7")
end

@testset "deleteSeries" begin
    xf, ws = _chart_data_sheet()
    c = OC.addChart(ws, :line; anchor="H2:O18")
    for col in "BCD"
        OC.addSeries(c, "$(col)2:$(col)7"; categories="A2:A7", name_ref="$(col)1")
    end
    OC.setLegendEntryDeleted(c, [3], true)
    cols = [OC.getSeriesLine(c, i).value.fill.fgcolor.rgb for i in 1:3]
    @test OC.deleteSeries(c, 2) === c
    @test [OC.getSeriesName(c, i) for i in 1:2] == ["North", "West"]
    @test [OC.getSeriesLine(c, i).value.fill.fgcolor.rgb for i in 1:2] == cols[[1, 3]]       # their colours kept
    @test OC.getLegendEntryDeleted(c, 2) === true
    OC.deleteSeries(c, 1)
    OC.deleteSeries(c, 1)
    @test OC.getChartSeriesCount(c) == 0
    OC.addSeries(c, "B2:B7")                                     # the chart left to fill
    @test OC.getChartSeriesCount(c) == 1
    @test_throws _EE OC.deleteSeries(c, 2)
    # XY: the series after the first keeps the x values it shared
    s = OC.addChart(ws, :scatter; anchor="H20:O36")
    OC.addSeries(s, "B2:B7"; categories="F2:F7")
    OC.addSeries(s, "C2:C7")
    OC.deleteSeries(s, 1)
    @test only(OC.getChartSeries(s)).categories.data == 1.5 .* (1:6)
    # a combo chart: no series left on one y axis leaves one y axis
    for (gone, left) in ((2, :column), (1, :line))
        m = OC.addChart(ws, :combo; anchor="H40:O56")
        OC.addSeries(m, "B2:B7"; categories="A2:A7", group=:column)
        OC.addSeries(m, "C2:C7"; group=:line)
        OC.deleteSeries(m, gone)
        @test (gone, count(a -> a.kind === :valAx, OC.getChartAxes(m))) == (gone, 1)
        @test OC.getChartSeriesCount(m) == 1
    end
    # refused: a stock chart's series, a histogram's
    st = OC.addChart(ws, :stock; anchor="H60:O76")
    foreach(col -> OC.addSeries(st, "$(col)2:$(col)7"), "BCD")
    @test_throws _EE OC.deleteSeries(st, 1)
    @test_throws _EE OC.deleteSeries(
        OC.addChartEx(ws, :histogram, "B2:B7"; anchor="H80:O96"), 1
    )
end

@testset "setChartAnchor" begin
    xf, ws = _chart_data_sheet()
    c = OC.addSeries(OC.addChart(ws, :column; anchor="H2:O18"), "B2:B7")
    @test OC.setChartAnchor(c, "B20:F30") === c
    @test (c.from, c.to) == ("B20", "F30")
    OC.setChartAnchor(c, OpenDocumentSpreadsheets.CellRange("C21:D22"))
    @test (c.from, c.to) == ("C21", "D22") && length(OC.getCharts(ws)) == 1
    dir = mktempdir()
    p = joinpath(dir, "moved.ods")
    writeods(p, xf)
    # a file's chart, cell-anchored: moved, then rows inserted above it
    f = openods(p; mode="rw")
    w = f["Data"]
    d = only(OC.getCharts(w))
    @test (d.from, d.to) == ("C21", "D22")
    OC.setChartAnchor(d, "A10:F24")
    @test (d.from, d.to) == ("A10", "F24")
    insertRows(w, 1; count=2)
    @test (d.from, d.to) == ("A12", "F26")
    OC.setChartSpaceFill(d, "DDEBF7")
    q = joinpath(dir, "moved2.ods")
    writeods(q, f)
    e = only(OC.getCharts(readods(q)))
    @test (e.from, e.to) == ("A12", "F26") &&
        OC.getChartSpaceShapeProps(e).fill.fgcolor.rgb == "DDEBF7"
    @test only(OC.getChartSeries(e)).values.ref == "Data.B4:B9"
    # moved to the cell it was in
    g = openods(q; mode="rw")
    x = only(OC.getCharts(g))
    OC.setChartAnchor(x, "A12:C20")
    @test (only(OC.getCharts(g)).from, only(OC.getCharts(g)).to) == ("A12", "C20")
    r = joinpath(dir, "moved3.ods")
    writeods(r, g)
    @test [(y.from, y.to) for y in OC.getCharts(readods(r))] == [("A12", "C20")]
    # a chart sheet's chart, anchored to the page: on cells from then on
    cs = OC.addSeries(OC.addChart(xf, :column; sheetname="Chart"), "Data.B2:B7")
    OC.setChartAnchor(cs, "B2:H15")
    @test (cs.sheet, cs.from, cs.to) == ("Chart", "B2", "H15")
    s = joinpath(dir, "sheet.ods")
    writeods(s, xf)
    @test [
        (y.sheet, y.from, y.to) for y in OC.getCharts(readods(s)) if y.sheet == "Chart"
    ] == [("Chart", "B2", "H15")]
    # a file's own, on the page: moved to cells, with rows inserted (the mapped save) and without
    for rows in (0, 2)
        f = openods(_ch("lo-charts-ops-base.ods"); mode="rw")
        n = length(OC.getCharts(f))
        b = OC.getChart(f, "opt_bubble")
        OC.setChartAnchor(b, "B3:H20")
        rows > 0 && insertRows(f[b.sheet], 1; count=rows)
        @test (b.from, b.to) == ("B$(3 + rows)", "H$(20 + rows)")
        t = joinpath(dir, "page$rows.ods")
        writeods(t, f)
        frames, orphans = chart_frames(t)
        @test isempty(orphans) && length(frames) == n
        @test only(x for x in frames if x.object == "opt_bubble").anchor == "B$(3 + rows)"
        back = readods(t)
        @test (OC.getChart(back, "opt_bubble").from, OC.getChart(back, "opt_bubble").to) ==
            ("B$(3 + rows)", "H$(20 + rows)")
        @test length(OC.getSeriesTrendlines(OC.getChart(back, "opt_bubble"), 1)) ==
            length(OC.getSeriesTrendlines(OC.getChart(f, "opt_bubble"), 1))
        if rows == 2 && lo_ok(LO_FIXTURE_MAJOR; what="a page chart moved to cells")
            lo_convert(
                t,
                "ods";
                outdir=joinpath(dir, "lo"),
                profile=lo_profile_url(joinpath(dir, "profile")),
            )
            # the same frames on the page and on cells (LibreOffice renames the objects)
            pos(p) = sort!([(x.sheet, x.anchor, x.endcell) for x in first(chart_frames(p))])
            @test pos(joinpath(dir, "lo", "page2.ods")) == pos(t)
            @test length(OC.getCharts(readods(joinpath(dir, "lo", "page2.ods")))) == n
        end
    end
    # a flat file's own chart can't be moved
    flat = openods(_ch("lo-charts-flat-cf.fods"); mode="rw")
    @test_throws _EE OC.setChartAnchor(first(OC.getCharts(flat)), "A1:B2")
end

@testset "setPlotAreaFill and setChartSpaceFill" begin
    xf, ws = _chart_data_sheet()
    for kind in (:column, :pie)
        c = OC.addSeries(OC.addChart(ws, kind; anchor="H2:O18"), "B2:B7")
        OC.setPlotAreaFill(c, "E2EFDA")
        OC.setChartSpaceFill(c, :accent1)
        @test OC.getPlotAreaShapeProps(c).fill.fgcolor.rgb == "E2EFDA"
        @test OC.getChartSpaceShapeProps(c).fill.kind === :solid
        OC.setPlotAreaFill(c, :none)
        @test OC.getPlotAreaShapeProps(c).fill.kind === :none
        OC.setChartSpaceFill(c, :inherit)
        @test OC.getChartSpaceShapeProps(c).fill === nothing
    end
end

@testset "data label positions" begin
    xf, ws = _chart_data_sheet()
    c = OC.addChart(ws, :column; anchor="H2:O18")
    OC.addSeries(c, "B2:B7")
    OC.addSeries(c, "C2:C7")
    OC.setLabelFlag(c, 1, :value, true)
    @test OC.getDataLabelPosition(c, 1) === nothing
    OC.setDataLabelPosition(c, 1, :outsideEnd)                    # Excel's name
    @test OC.getDataLabelPosition(c, 1) === :outEnd &&
        OC.getDataLabelPosition(c, 1; point=2) === :outEnd
    OC.setDataLabelPosition(c, 1, :inBase; point=2)
    @test OC.getDataLabelPosition(c, 1; point=2) === :inBase &&
        OC.getDataLabelPosition(c, 1; point=3) === :outEnd
    OC.setDataLabelPosition(c, 1, :ctr)                           # the point placed one by one too
    @test OC.getDataLabelPosition(c, 1; point=2) === :ctr
    OC.setDataLabelPosition(c, 1, :inherit)
    @test OC.getDataLabelPosition(c, 1) === nothing &&
        OC.getDataLabelPosition(c, 1; point=2) === nothing
    @test_throws _EE OC.setDataLabelPosition(c, 1, :l)            # not on a column chart
    @test_throws _EE OC.setDataLabelPosition(c, 1, :sideways)
    @test_throws _EE OC.setDataLabelPosition(c, 3, :ctr)
    @test_throws _EE OC.setDataLabelPosition(c, 1, :ctr; point=0)
    OC.setLabelDeleted(c, 1, 4, true)
    @test_throws _EE OC.setDataLabelPosition(c, 1, :ctr; point=4)
    # what LibreOffice keeps for each kind (it replaces any other with its default when it reads the file)
    for (kind, ok, no) in (
        (:bar, :r, :t),
        (:stackedColumn, :inBase, :outEnd),
        (:line, :l, :inEnd),
        (:area, :t, :b),
        (:pie, :bestFit, :t),
        (:doughnut, :ctr, :outEnd),
        (:radar, :outEnd, :inEnd),
        (:filledRadar, :outEnd, :ctr),
    )
        k = OC.addSeries(OC.addChart(ws, kind; anchor="H20:O36"), "B2:B7")
        OC.setDataLabelPosition(k, 1, ok)
        @test (kind, OC.getDataLabelPosition(k, 1)) == (kind, ok)
        @test_throws _EE OC.setDataLabelPosition(k, 1, no)
    end
    st = OC.addChart(ws, :stock; anchor="H40:O56")
    foreach(col -> OC.addSeries(st, "$(col)2:$(col)7"), "BCD")
    @test_throws _EE OC.setDataLabelPosition(st, 1, :ctr)
end

@testset "a pie's legend entries are its points" begin
    xf, ws = _chart_data_sheet()
    p = OC.addSeries(OC.addChart(ws, :pie; anchor="H2:O18"), "B2:B7"; categories="A2:A7")
    OC.setLegendEntryDeleted(p, [2, 5], true)
    @test [OC.getLegendEntryDeleted(p, k) for k in 1:6] == [nothing, true, nothing, nothing, true, nothing]
    OC.setLegendEntryDeleted(p, [5], :inherit)
    @test OC.getLegendEntryDeleted(p, 5) === nothing
    @test_throws _EE OC.setLegendEntryDeleted(p, [7], true)
end

@testset "LibreOffice keeps the changes" begin
    xf, ws = _chart_data_sheet()
    c = OC.addChart(ws, :column; anchor="H2:O18")
    foreach(
        col -> OC.addSeries(c, "$(col)2:$(col)7"; categories="A2:A7", name_ref="$(col)1"),
        "BCD",
    )
    OC.deleteSeries(c, 2)
    OC.setSeriesRange(c, 2; values="D2:D5")
    OC.setLabelFlag(c, 1, :value, true)
    OC.setDataLabelPosition(c, 1, :inEnd)
    OC.setDataLabelPosition(c, 1, :outEnd; point=3)
    OC.setChartSpaceFill(c, "FFF2CC")
    OC.setPlotAreaFill(c, :none)
    OC.setChartAnchor(c, "B10:G25")
    p = OC.addSeries(OC.addChart(ws, :pie; anchor="H30:O46"), "B2:B4"; categories="A2:A4")
    OC.setSeriesRange(p, 1; values="B2:B7", categories="A2:A7")
    OC.setLegendEntryDeleted(p, [2], true)
    probe(x) =
        if x.name == c.name
            (
                (x.from, x.to),
                [s.name for s in OC.getChartSeries(x)],
                [s.values.ref for s in OC.getChartSeries(x)],
                OC.getDataLabelPosition(x, 1),
                OC.getDataLabelPosition(x, 1; point=3),
                OC.getChartSpaceShapeProps(x).fill.fgcolor.rgb,
                OC.getPlotAreaShapeProps(x).fill.kind,
            )
        else
            (
                only(OC.getChartSeries(x)).categories.data,
                OC.getLegendEntryDeleted(x, 2),
                length(OC.getSeriesDataPoints(x, 1)),
            )
        end
    want = Dict(x.name => probe(x) for x in OC.getCharts(xf))
    @test want[c.name][1] == ("B10", "G25") &&
        want[p.name][1] == ["Jan", "Feb", "Mar", "Apr", "May", "Jun"]
    if lo_ok(LO_FIXTURE_MAJOR)
        dir = mktempdir()
        f = joinpath(dir, "edited.ods")
        writeods(f, xf)
        out = joinpath(dir, "lo")
        lo_convert(f, "ods"; outdir=out, profile=lo_profile_url(joinpath(dir, "profile")))
        got = Dict(
            x.name => probe(x) for x in OC.getCharts(readods(joinpath(out, "edited.ods")))
        )
        for (k, v) in want
            @test (k, got[k]) == (k, v)
        end
    end
end

# The `local-table` of each chart object in a saved file: object name => rows (the header row first),
# each cell (value type, value or text, the range noted on it).
function _local_tables(path)
    z = ZipArchives.ZipReader(read(path))
    els(n) = (c for c in XML.children(n) if XML.nodetype(c) === XML.Element)
    function find(n, tag)
        for c in els(n)
            XML.tag(c) == tag && return c
            d = find(c, tag)
            d === nothing || return d
        end
        return nothing
    end
    function each(f, n, tag)
        for c in els(n)
            XML.tag(c) == tag ? f(c) : each(f, c, tag)
        end
        return nothing
    end
    text(n) =
        if n === nothing
            ""
        else
            join(XML.value(c) for c in XML.children(n) if XML.nodetype(c) === XML.Text)
        end
    out = Dict{String,Vector{Vector{Tuple{String,String,String}}}}()
    for name in ZipArchives.zip_names(z)
        m = match(r"^(.+)/content\.xml$", name)
        m === nothing && continue
        t = find(parse(XML.Node, String(ZipArchives.zip_readentry(z, name))), "table:table")
        t === nothing && continue
        rows = Vector{Tuple{String,String,String}}[]
        each(t, "table:table-row") do r
            cells = Tuple{String,String,String}[]
            each(r, "table:table-cell") do c
                a = something(XML.attributes(c), Dict{String,String}())
                ty = get(a, "office:value-type", "")
                v = if ty == "float"
                    a["office:value"]
                else
                    XML.unescape(text(find(c, "text:p")))
                end
                return push!(cells, (ty, v, XML.unescape(text(find(c, "svg:desc")))))
            end
            return push!(rows, cells)
        end
        out[m.captures[1]] = rows
    end
    return out
end
function _cell_same(a, b)
    return a[1] == b[1] &&
           a[3] == b[3] &&
           (
               if a[1] == "float"
                   (
                       x=parse(Float64, a[2]);
                       y=parse(Float64, b[2]);
                       isnan(x) && isnan(y) || isapprox(x, y; rtol=1e-12)
                   )
               else
                   a[2] == b[2]
               end
           )
end

@testset "refreshChartData" begin
    xf, ws = _chart_data_sheet()
    ws["B3"] = missing
    ws["C4"] = "n/a"
    ws["D5"] = Date(2024, 1, 5)
    ws["E6"] = true
    c = OC.addChart(ws, :column; anchor="H2:O18")
    OC.addSeries(c, "B2:B7"; categories="A2:A7", name_ref="B1")
    OC.addSeries(c, "C2:C7"; name="typed")
    OC.addSeries(c, "E2:E7")
    OC.setSeriesErrorBars(c, 1; type=:range, plus="F2:F7", minus="D2:D7")
    dir = mktempdir()
    f = joinpath(dir, "fresh.ods")
    writeods(f, xf)
    @test isempty(_local_tables(f))                              # a chart made here has none
    @test OC.refreshChartData(c) === c
    f = joinpath(dir, "refreshed.ods")
    writeods(f, xf)
    t = only(values(_local_tables(f)))
    @test t[1] == [
        ("", "", ""),
        ("string", "North", "Data.B1:Data.B1"),
        ("string", "Column F", ""),
        ("string", "Column D", ""),
        ("string", "typed", ""),
        ("string", "Column E", ""),
    ]
    @test t[2] == [
        ("string", "Jan", "Data.A2:Data.A7"),
        ("float", "13", "Data.B2:Data.B7"),
        ("float", "1.5", "Data.F2:Data.F7"),
        ("float", "12", "Data.D2:Data.D7"),
        ("float", "37", "Data.C2:Data.C7"),
        ("float", "1", "Data.E2:Data.E7"),
    ]
    @test t[3][2] == ("float", "NaN", "") && t[4][5] == ("float", "NaN", "")      # blank and text: no value
    @test t[5][4][2] == "45296" && t[6][6][2] == "1"                          # a date's day number, true as 1
    @test length(t) == 7
    # again, after a cell changes: the copy follows, and there is still one
    ws["B2"] = 120
    OC.refreshChartData(c)
    f = joinpath(dir, "again.ods")
    writeods(f, xf)
    t = only(values(_local_tables(f)))
    @test t[2][2] == ("float", "120", "Data.B2:Data.B7")
    @test OC.getChartSeries(c)[1].values.data[1] == 120
    # XY: x values the first series shares are written once, and kept off the series sharing them
    s = OC.addChart(ws, :scatter; anchor="H20:O36")
    OC.addSeries(s, "B2:B7"; categories="F2:F7")
    OC.addSeries(s, "C2:C7"; categories="E2:E7")
    OC.addSeries(s, "D2:D7"; categories="F2:F7")
    xs = [r.categories for r in OC.getChartRanges(s)]
    OC.refreshChartData(s)
    @test [r.categories for r in OC.getChartRanges(s)] == xs              # read the same
    # a bubble chart: x, y and sizes
    b = OC.addChart(ws, :bubble; anchor="H40:O56")
    OC.addSeries(b, "B2:B7"; categories="F2:F7", bubble_sizes="E2:E7", name_ref="B1")
    OC.refreshChartData(b)
    # a sheet or a file: every chart but a histogram
    OC.addChartEx(ws, :histogram, "B2:B7"; anchor="H60:O76")
    @test OC.refreshChartData(ws) == 3 && OC.refreshChartData(xf) == 3
    @test_throws _EE OC.refreshChartData(OC.getCharts(ws)[end])
    f = joinpath(dir, "all.ods")
    writeods(f, xf)
    ts = _local_tables(f)
    @test length(ts) == 3
    tb = only(t for t in values(ts) if t[1][end][2] == "North" && length(t[1]) == 4)
    @test [x[2] for x in tb[1]] == ["", "Column F", "Column B", "North"] && tb[2][1] == ("string", "1", "")
    z = ZipArchives.ZipReader(read(f))
    texts = [
        String(ZipArchives.zip_readentry(z, n)) for
        n in ZipArchives.zip_names(z) if endswith(n, "/content.xml")
    ]
    @test count(
        "<chart:domain",
        only(x for x in texts if occursin("chart:class=\"chart:scatter\"", x)),
    ) == 2
    tx = only(t for t in values(ts) if length(t[1]) == 6 && t[1][2][2] == "Column F")
    @test [x[2] for x in tx[1]] == ["", "Column F", "Column B", "Column E", "Column C", "Column D"]
    # a file's own chart: its old copy replaced
    own = openods(_ch("lo-charts-own.ods"); mode="rw")
    oc = first(
        x for x in OC.getCharts(own) if x isa OC.Chart && OC.getChartSeriesCount(x) > 0
    )
    r = OC.getChartSeries(oc)[1].values
    sheet, cell = split(r.ref, '.')
    own[replace(strip(sheet, '\''), "''" => "'")][first(split(cell, ':'))] = 4242
    OC.refreshChartData(oc)
    f = joinpath(dir, "own.ods")
    writeods(f, own)
    @test any(t -> any(row -> any(x -> x[2] == "4242", row), t), values(_local_tables(f)))
end

@testset "LibreOffice writes the same copy of the data" begin
    lo_ok(LO_FIXTURE_MAJOR) || return nothing
    xf, ws = _chart_data_sheet()
    ws["B3"] = missing
    ws["C4"] = "n/a"
    ws["D5"] = Date(2024, 1, 5)
    ws["A8"] = 2.5
    ws["B8"] = 0.1 + 0.2
    c = OC.addChart(ws, :column; anchor="H2:O18")
    OC.addSeries(c, "B2:B7"; categories="A2:A7", name_ref="B1")
    OC.addSeries(c, "C2:C7"; name="typed")
    OC.setSeriesErrorBars(c, 1; type=:range, plus="F2:F7", minus="E2:E7")
    s = OC.addChart(ws, :scatter; anchor="H20:O36")
    OC.addSeries(s, "B2:B7"; categories="D2:D7", name_ref="B1")
    OC.addSeries(s, "C2:C7"; categories="F2:F7")
    OC.addSeries(s, "E2:E7"; categories="D2:D7")
    OC.setSeriesErrorBars(s, 1; type=:range, plus="F2:F7", direction=:x)
    b = OC.addChart(ws, :bubble; anchor="H40:O56")
    OC.addSeries(b, "B2:B7"; categories="D2:D7", bubble_sizes="E2:E7")
    OC.addSeries(b, "C2:C7"; categories="D2:D7", bubble_sizes="F2:F7")
    OC.addSeries(OC.addChart(ws, :pie; anchor="H60:O76"), "B2:B8"; categories="A2:A8")
    l = OC.addChart(ws, :line; anchor="H80:O96")
    OC.addSeries(l, "B2:B7")
    OC.addSeries(l, "C2:C5")
    r = OC.addChart(ws, :column; anchor="H100:O116")
    OC.addSeries(r, "B2:D2"; categories="B1:D1", name_ref="A2")
    OC.addSeries(r, "B3:D3"; name="lit")
    st = OC.addChart(ws, :stock; anchor="H120:O136")
    foreach(col -> OC.addSeries(st, "$(col)2:$(col)7"; categories="A2:A7"), "BCD")
    @test OC.refreshChartData(xf) == 7
    dir = mktempdir()
    f = joinpath(dir, "data.ods")
    writeods(f, xf)
    lo_convert(
        f,
        "ods";
        outdir=joinpath(dir, "lo"),
        profile=lo_profile_url(joinpath(dir, "profile")),
    )
    ours, theirs = _local_tables(f), _local_tables(joinpath(dir, "lo", "data.ods"))
    @test sort!(collect(keys(ours))) == sort!(collect(keys(theirs)))
    for (k, t) in ours
        u = theirs[k]
        @test (k, size(t), length.(t)) == (k, size(u), length.(u))
        length.(t) == length.(u) || continue
        @test (k, all(_cell_same(a, b) for (x, y) in zip(t, u) for (a, b) in zip(x, y))) ==
            (k, true)
    end
end

@testset "how a chart plots empty cells" begin
    xf, ws = _chart_data_sheet()
    c = OC.addChart(ws, :line; anchor="H2:O18")
    OC.addSeries(c, "B2:B7")
    d = OC.addChart(ws, :line; anchor="H20:O36", emptyCells=:zero)
    @test OC.getChartDispBlanksAs(d) === :zero
    for (how, reads) in
        (:gap => :gap, :zero => :zero, :span => :span, :blank => :gap, :connect => :span)
        @test OC.setChartDispBlanksAs(c, how) === c
        @test OC.getChartDispBlanksAs(c) === reads
    end
    @test OC.getChartDispBlanksAs(d) === :zero      # another chart's setting is its own
    io = IOBuffer()
    writeods(io, xf)
    @test OC.getChartDispBlanksAs(OC.getCharts(readods(IOBuffer(take!(io))))[1]) === :span
    OC.setChartDispBlanksAs(c, :inherit)
    @test OC.getChartDispBlanksAs(c) === nothing
    @test_throws _EE OC.setChartDispBlanksAs(c, :never)
end

@testset "the cells a chart's data comes from: rows, gaps and labels" begin
    E = OpenDocumentSpreadsheets.ODSError
    xf, ws = _chart_data_sheet()
    # the wizard's labels, and series that run along rows
    for (row, col, want) in (
        (true, true, ["North", "South"]),
        (true, false, ["Month", "North", "South"]),
        (false, true, 2),
        (false, false, 3),
    )
        c = OC.addChart(
            ws,
            :column;
            anchor="H2:O18",
            data="A1:C7",
            firstRowLabels=row,
            firstColumnLabels=col,
        )
        s = OC.getChartSeries(c)
        @test want isa Int ? length(s) == want : [x.name for x in s] == want
        @test all(x -> (x.categories === nothing) == !col, s)
    end
    # categories given to a chart that had none
    c = OC.addChart(ws, :column; anchor="H20:O36")
    OC.addSeries(c, "B2:B7")
    @test OC.getChartSeries(c)[1].categories === nothing
    OC.setSeriesRange(c, 1; categories="A2:A7")
    @test OC.getChartSeries(c)[1].categories.data ==
        ["Jan", "Feb", "Mar", "Apr", "May", "Jun"]
    # a series along a row, with an empty cell among its categories, saved with the chart's own table
    ws["J1"] = "a"
    ws["L1"] = "c"
    ws["J2:L2"] = [1 2 3]
    r = OC.addChart(ws, :line; anchor="H40:O56")
    OC.addSeries(r, "J2:L2"; categories="J1:L1")
    back = readods(writeods(joinpath(mktempdir(), "row.ods"), xf))
    s = only(OC.getChartSeries(getCharts(back)[end]))
    @test s.values.data == [1, 2, 3] && isequal(s.categories.data, ["a", missing, "c"])
    # columns of different lengths are padded in the chart's data
    p = OC.addChart(ws, :line; anchor="H60:O76")
    OC.addSeries(p, "B2:B7"; name_ref="B1")
    OC.addSeries(p, "C2:C4"; name_ref="C1")
    t = OC.getChartData(p)
    @test isequal(Tables.getcolumn(t, :South), [37, 34, 31, missing, missing, missing])
    # a name cell that is empty names nothing
    OC.setSeriesName(p, 2, CellRef("Z99"))
    @test OC.getChartSeries(p)[2].name === nothing
    # whole columns and rows as ranges
    @test only(OC._range_areas("Data.A:Data.B"))[2:3] == (1:SheetCore.MAX_ROWS, 1:2)
    @test only(OC._range_areas("Data.3:Data.4"))[2:3] == (3:4, 1:SheetCore.MAX_COLS)
    # a sheet with no charts says so
    addsheet!(xf, "Empty")
    @test_throws "It has no charts." OC.getChart(xf["Empty"], "none")
end
