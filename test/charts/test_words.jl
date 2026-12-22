# The chart API that stays the same between versions: fixed words read back as Symbols, as they are set,
# and the deprecated names. Uses `OC` and `_chart_data_sheet` from the files before.

# A line chart for each dash, with a cap, and a column chart with error bars of
# each type.
function _words_charts()
    xf, ws = _chart_data_sheet()
    dashes = sort!(collect(keys(OC._DASHES)))
    lines = Pair{String,Any}[]                           # where each chart is => what it was given
    for (k, d) in enumerate(dashes)
        c = OC.addSeries(
            OC.addChart(ws, :line; anchor="H$(20k):O$(20k + 16)"),
            "B2:B7";
            categories="A2:A7",
        )
        OC.setSeriesLine(c, 1; dash=d, cap=(:rnd, :sq, :flat)[mod1(k, 3)])
        push!(lines, "H$(20k)" => (d, (:rnd, :sq, :flat)[mod1(k, 3)], nothing))
    end
    bars = OC.addChart(ws, :column; anchor="Q2:X18")
    for (k, t) in enumerate((:fixed, :percent, :stdDev, :stdErr, :range))
        OC.addSeries(bars, "B2:B7"; categories="A2:A7")
        if t === :range
            OC.setSeriesErrorBars(bars, k; type=t, plus="E2:E7", minus="E2:E7", bars=:plus)
        elseif t === :stdErr
            OC.setSeriesErrorBars(bars, k; type=t, bars=:minus)
        else
            OC.setSeriesErrorBars(bars, k; type=t, value=k)
        end
    end
    return xf, dashes, lines
end
_line_words(c) = (l=OC.getSeriesLine(c, 1).value; (l.dash, l.cap, l.join))
_chart_at(x, cell) = only(c for c in getCharts(x) if c.from == cell)
function _bar_words(c)
    return [
        (e.direction, e.bar_type, e.value_type, e.value) for
        i in 1:OC.getChartSeriesCount(c) for e in OC.getSeriesErrorBars(c, i)
    ]
end

@testset "fixed words read back as Symbols" begin
    xf, dashes, lines = _words_charts()
    for (at, want) in lines
        @test (at, _line_words(_chart_at(xf, at))) == (at, want)
    end
    bars = _chart_at(xf, "Q2")
    @test _bar_words(bars) == [
        (:y, :both, :fixed, 1.0),
        (:y, :both, :percent, 2.0),
        (:y, :both, :stdDev, 3.0),
        (:y, :minus, :stdErr, nothing),
        (:y, :plus, :range, nothing),
    ]
    # Excel's dash names read back as the ones LibreOffice's import writes; a solid line as :solid
    c = _chart_at(xf, "H20")
    OC.setSeriesLine(c, 1; dash=:roundDot)
    @test OC.getSeriesLine(c, 1).value.dash === :sysDot
    OC.setSeriesLine(c, 1; dash=:longDash)
    @test OC.getSeriesLine(c, 1).value.dash === :lgDash
    OC.setSeriesLine(c, 1; dash=:solid)
    @test OC.getSeriesLine(c, 1).value.dash === :solid
    # a join, which only another program's file has (LibreOffice's chart lines have none)
    @test OC._line(Dict("draw:stroke" => "solid", "draw:stroke-linejoin" => "bevel")).join ===
        :bevel
    # another file's dash: its name, as a Symbol
    @test OC._dash_word("Fine_20_Dashed") === Symbol("Fine_20_Dashed")
    @test OC._dash_word("odsfDashNotOne") === :odsfDashNotOne
    # text: an underline as DrawingML names it
    OC.setLabelTextProp(c, 1, :under, :wavy)
    @test OC.getLabelTextProp(c, 1, :under).value === :wavy
    OC.setLabelTextProp(c, 1, :strike, true)
    @test OC.getLabelTextProp(c, 1, :strike).value === :sngStrike
    # the keyword constructors take a String or a Symbol; a fill's name stays a String
    @test OC.DrawingLine(; dash="sysDot", cap=:rnd, join="bevel") ==
        OC.DrawingLine(; dash=:sysDot, cap="rnd", join=:bevel)
    @test OC.DrawingLine(; dash="sysDot").dash === :sysDot
    @test OC.DrawingRunProps(; under="sng", strike="noStrike", caps="all").under === :sng
    @test OC.DrawingRunProps(; caps="all").caps === :all
    @test OC.DrawingParaProps(; align="ctr").align === :ctr
    b = OC.DrawingBodyProps(;
        rotation=90,
        vertical="vert",
        wrap=:square,
        anchor="ctr",
        vertoverflow="clip",
        horzoverflow=:overflow,
    )
    @test (b.rotation, b.vertical, b.wrap, b.anchor, b.vertoverflow, b.horzoverflow) ==
        (90, :vert, :square, :ctr, :clip, :overflow)
    @test OC.DrawingFill(:pattern; preset="Black 45 Degrees").preset == "Black 45 Degrees"
    @test sprint(show, OC.DrawingLine(; width=2.0, dash=:sysDot)) ==
        "DrawingLine(2.0pt, sysDot)"
    @test sprint(show, only(OC.getSeriesErrorBars(bars, 2))) ==
        "ChartErrorBars(y, both, percent 2.0, series idx 1)"
    # LibreOffice keeps them all, and reads back the same
    if lo_ok(LO_FIXTURE_MAJOR; what="dashes, caps, joins and error bar types")
        mktempdir() do dir
            path = joinpath(dir, "words.ods")
            xf, _ = _words_charts()
            OpenDocumentSpreadsheets.writeods(path, xf)
            lo_convert(
                path,
                "ods";
                outdir=joinpath(dir, "lo"),
                profile=lo_profile_url(joinpath(dir, "profile")),
            )
            seen(f) = (
                x=readods(f);
                (
                    [_line_words(_chart_at(x, at)) for (at, _) in lines],
                    _bar_words(_chart_at(x, "Q2")),
                )
            )
            ours, theirs = seen(path), seen(joinpath(dir, "lo", "words.ods"))
            @test ours[1] == [w for (_, w) in lines]
            # LibreOffice leaves out a flat cap, its default, so it reads as `nothing` there
            flat(ws) = [(d, something(cap, :flat), j) for (d, cap, j) in ws]
            @test (flat(ours[1]), ours[2]) == (flat(theirs[1]), theirs[2])
        end
    end
end

@testset "deprecated names" begin
    E = OpenDocumentSpreadsheets.ODSError
    xf, ws = _chart_data_sheet()
    c = OC.addSeries(OC.addChart(ws, :column; anchor="H2:O18"), "B2:B7"; categories="A2:A7")
    h = OC.addSeries(OC.addChart(ws, :histogram; anchor="H20:O36"), "B2:B7")
    OC.setDataLabelPosition(h, 1, :inEnd)
    @test (@test_deprecated OC.getLabelPosition(h, 1)) ===
        OC.getDataLabelPosition(h, 1) ===
        :inEnd
    @test_throws E OC.getDataLabelPosition(h, 1; pareto=true)
    @test_throws E OC.getDataLabelPosition(c, 1; pareto=true)
    @test (@test_deprecated OC.getChartLegend(c)) isa OpenDocumentSpreadsheets.XML.Node
end
