# Reading a chart's formatting: XLSX.jl's getters, filled from the chart's ODF
# styles. LibreOffice keeps every part's formatting in its own automatic style; its cascade is
# a point's style, then its series'.

#
# Styles to values
#

# A length (`0.3cm`, `2mm`, `1pt`, `0.1in`) in points, to 2 decimals.
function _pt(v::Union{Nothing,AbstractString})
    return (
        p=v === nothing ? nothing : _length_pt(v);
        p === nothing ? nothing : round(p; digits=2)
    )
end
_bool(v) = v === nothing ? nothing : v == "true"
_num(v) = v === nothing ? nothing : tryparse(Float64, v)

# A colour attribute, with its theme slot when it follows the document's theme.
function _color(d::Dict{String,String}, attr::String, theme::String; alpha::Float64=1.0)
    v = get(d, attr, nothing)
    v === nothing && return nothing
    argb = SheetCore.parse_odf_color(v)          # `transparent`, or no colour: none
    argb === nothing && return nothing
    t = get(d, theme, nothing)
    rgb = argb[3:end]
    return if t === nothing
        DrawingColor(:srgb, rgb, Pair{Symbol,Int}[], rgb, alpha)
    else
        DrawingColor(:scheme, t, Pair{Symbol,Int}[], rgb, alpha)
    end
end

function _opacity(d)
    return (
        t=get(d, "draw:opacity", nothing);
        t === nothing ? 1.0 : something(tryparse(Float64, rstrip(t, '%')), 100.0) / 100
    )
end

function _fill(d::Dict{String,String})
    f = get(d, "draw:fill", nothing)
    c = _color(d, "draw:fill-color", "@loext:fill-complex-color"; alpha=_opacity(d))
    f === nothing && c === nothing && return nothing
    f == "none" && return DrawingFill(:none)
    f == "gradient" &&
        return DrawingFill(:gradient; preset=get(d, "draw:fill-gradient-name", nothing))
    f == "hatch" && return DrawingFill(
        :pattern; fgcolor=c, preset=get(d, "draw:fill-hatch-name", nothing)
    )
    f == "bitmap" &&
        return DrawingFill(:blip; preset=get(d, "draw:fill-image-name", nothing))
    return DrawingFill(:solid; fgcolor=c)
end

# Line caps as XLSX.jl names them and as ODF writes them (the setter also takes `:round` and `:square`),
# and back: the getters' table is the setters' turned round, not kept apart.
const _CAPS_ODF = Dict(:rnd => "round", :sq => "square", :flat => "butt")
const _CAP_ALIASES = Dict(:round => :rnd, :square => :sq)
const _CAPS = Dict(v => k for (k, v) in _CAPS_ODF)

# A dash as the setters name it: one made here (`odsfDashSysDot` is `:sysDot`), else its name in the file.
function _dash_word(name::AbstractString)
    if startswith(name, "odsfDash")
        d = Symbol(lowercasefirst(name[(ncodeunits("odsfDash") + 1):end]))
        haskey(_DASHES, d) && return d
    end
    return Symbol(name)
end
function _line(d::Dict{String,String})
    s = get(d, "draw:stroke", nothing)
    c = _color(d, "svg:stroke-color", "@loext:stroke-complex-color")
    w = _pt(get(d, "svg:stroke-width", nothing))
    cap = get(d, "svg:stroke-linecap", nothing)
    join = get(d, "draw:stroke-linejoin", nothing)
    (
        s === nothing &&
        c === nothing &&
        w === nothing &&
        cap === nothing &&
        join === nothing
    ) && return nothing
    s == "none" && return DrawingLine(; fill=DrawingFill(:none))
    dash = if s == "dash"
        (n=get(d, "draw:stroke-dash", nothing); n === nothing ? :dash : _dash_word(n))
    elseif s === nothing
        nothing
    else
        :solid
    end
    return DrawingLine(;
        fill=c === nothing ? nothing : DrawingFill(:solid; fgcolor=c),
        width=w,
        dash,
        cap=cap === nothing ? nothing : get(_CAPS, cap, cap),
        join=join == "none" ? nothing : join,
    )
end

function _shape(d::Dict{String,String})
    f = _fill(d)
    l = _line(d)
    return if f === nothing && l === nothing
        nothing
    else
        DrawingShapeProps(f, l, nothing, nothing, nothing)
    end
end

const _UNDER = Dict(
    "solid" => "sng",
    "wave" => "wavy",
    "dotted" => "dotted",
    "dash" => "dash",
    "long-dash" => "dashLong",
    "dot-dash" => "dotDash",
    "dot-dot-dash" => "dotDotDash",
)
function _runprops(d::Dict{String,String})
    any(
        k ->
            startswith(k, "fo:") ||
            startswith(k, "style:font") ||
            startswith(k, "style:text-") ||
            k == "style:letter-kerning",
        keys(d),
    ) || return nothing
    under = let st = get(d, "style:text-underline-style", nothing)
        if st === nothing
            nothing
        elseif st == "none"
            "none"
        elseif get(d, "style:text-underline-type", "") == "double"
            "dbl"
        else
            (
                u=get(_UNDER, st, st);
                get(d, "style:text-underline-width", "") == "bold" ? u * "Heavy" : u
            )
        end
    end
    strike = let st = get(d, "style:text-line-through-style", nothing)
        if st === nothing
            nothing
        elseif st == "none"
            "noStrike"
        elseif get(d, "style:text-line-through-type", "") == "double"
            "dblStrike"
        else
            "sngStrike"
        end
    end
    caps = if get(d, "fo:font-variant", "") == "small-caps"
        "small"
    elseif get(d, "fo:text-transform", "") == "uppercase"
        "all"
    else
        nothing
    end
    base = let p = get(d, "style:text-position", nothing)
        if p === nothing
            nothing
        elseif startswith(p, "super")
            0.33
        elseif startswith(p, "sub")
            -0.33
        else
            (
                x=tryparse(Float64, rstrip(first(split(p)), '%'));
                x === nothing ? nothing : x / 100
            )
        end
    end
    w = get(d, "fo:font-weight", nothing)
    i = get(d, "fo:font-style", nothing)
    lang = get(d, "fo:language", nothing)
    lang !== nothing && haskey(d, "fo:country") && (lang *= "-" * d["fo:country"])
    color = _color(d, "fo:color", "@loext:char-complex-color")
    sz = _pt(get(d, "fo:font-size", nothing))
    sp = get(d, "fo:letter-spacing", nothing)
    return DrawingRunProps(;
        lang,
        size=sz,
        bold=w === nothing ? nothing : w in ("bold", "600", "700", "800", "900"),
        italic=i === nothing ? nothing : i in ("italic", "oblique"),
        under,
        strike,
        caps,
        baseline=base,
        spacing=sp === nothing || sp == "normal" ? nothing : _pt(sp),
        fill=color === nothing ? nothing : DrawingFill(:solid; fgcolor=color),
        line=get(d, "style:text-outline", "") == "true" ? DrawingLine() : nothing,
        latin=something(
            get(d, "style:font-name", nothing),
            get(d, "fo:font-family", nothing),
            Some(nothing),
        ),
        ea=something(
            get(d, "style:font-name-asian", nothing),
            get(d, "style:font-family-asian", nothing),
            Some(nothing),
        ),
        cs=something(
            get(d, "style:font-name-complex", nothing),
            get(d, "style:font-family-complex", nothing),
            Some(nothing),
        ),
    )
end

function _rotation(d)
    return (
        r=get(d, "style:rotation-angle", nothing);
        r === nothing ? nothing : _num(replace(r, "deg" => ""))
    )
end

# An element's text properties, as XLSX.jl's `txPr`: one empty paragraph with them as its defaults.
function _txpr(doc::_ChartDoc, n)
    n === nothing && return nothing
    d = _style(doc, n)
    rp = _runprops(d)
    rp === nothing && _rotation(d) === nothing && return nothing
    return DrawingText(
        DrawingBodyProps(; rotation=_rotation(d)),
        nothing,
        [DrawingParagraph(DrawingParaProps(; defprops=rp), DrawingRun[], nothing, nothing)],
        nothing,
    )
end

# An element's paragraphs as a DrawingText: runs with their spans' properties, line breaks as runs.
function _drawing_text(doc::_ChartDoc, n)
    n === nothing && return nothing
    paras = DrawingParagraph[]
    for p in _children(n, "text:p")
        runs = DrawingRun[]
        walk(x, props) =
            for c in XML.children(x)
                t = XML.nodetype(c)
                if t === XML.Text
                    push!(
                        runs, DrawingRun(:run, XML.unescape(XML.value(c)), props, nothing)
                    )
                elseif t === XML.Element
                    tg = XML.tag(c)
                    if tg == "text:line-break"
                        push!(runs, DrawingRun(:br, "\n", props, nothing))
                    elseif tg == "text:s"
                        push!(
                            runs,
                            DrawingRun(
                                :run, " "^_space_count(_get(c, "text:c")), props, nothing
                            ),
                        )
                    elseif tg == "text:tab"
                        push!(runs, DrawingRun(:run, "\t", props, nothing))
                    elseif tg == "text:span"
                        sn = _get(c, "text:style-name")
                        walk(
                            c,
                            if sn === nothing
                                props
                            else
                                _runprops(get(doc.styles, sn, Dict{String,String}()))
                            end,
                        )
                    else
                        walk(c, props)
                    end
                end
            end
        walk(p, nothing)
        push!(paras, DrawingParagraph(nothing, runs, nothing, nothing))
    end
    d = _style(doc, n)
    return DrawingText(DrawingBodyProps(; rotation=_rotation(d)), nothing, paras, nothing)
end

#
# Parts of the chart
#

_title_node(doc) = get(_children(doc.chart, "chart:title"), 1, nothing)
_legend_node(doc) = get(_children(doc.chart, "chart:legend"), 1, nothing)
function _wall_node(doc)
    return (
        pa=_plot_area(doc);
        pa === nothing ? nothing : get(_children(pa, "chart:wall"), 1, nothing)
    )
end
_maybe(f, x) = x === nothing ? nothing : f(x)

# A `chart:repeated` count (`nothing`: not given): read as the sheet reader reads a repeat count
# (Int64, cut to 1 … the sheet's rows), so 32-bit and 64-bit builds read a file alike.
_repeated(v) = v === nothing ? 1 : _file_count(v, 1, 1, SheetCore.MAX_ROWS)

"""
    getChartTitleText(c) -> Union{Nothing,DrawingText}

The chart's title as rich text: its paragraphs and runs, each run with its span's properties.
"""
getChartTitleText(c::AbstractChart) = (doc=_doc(c); _drawing_text(doc, _title_node(doc)))

"""
    getChartTitleShapeProps(c) -> Union{Nothing,DrawingShapeProps}
    getChartTitleTextProps(c) -> Union{Nothing,DrawingText}

The title's fill and border, and its text properties.
"""
function getChartTitleShapeProps(c::AbstractChart)
    return (doc=_doc(c); _maybe(n -> _shape(_style(doc, n)), _title_node(doc)))
end
getChartTitleTextProps(c::AbstractChart) = (doc=_doc(c); _txpr(doc, _title_node(doc)))

"""
    getChartTitleRef(c) -> Nothing
    getChartTitleRange(c) -> Nothing
    getAutoTitleDeleted(c) -> Nothing

Always `nothing`: LibreOffice's titles can't follow a cell, and it has no automatic titles.
"""
getChartTitleRef(::AbstractChart) = nothing
getChartTitleRange(::AbstractChart) = nothing
getAutoTitleDeleted(::AbstractChart) = nothing

"""
    getChartLegend(c) -> Union{Nothing,XML.Node}

The `chart:legend` element, or `nothing` when the chart has no legend.

!!! warning "Deprecated"
    This gives the file's own XML, and will be removed. Read a legend with
    [`getLegendPos`](@ref), [`getLegendOverlay`](@ref), [`getLegendShapeProps`](@ref) and
    [`getLegendTextProps`](@ref).
"""
function getChartLegend(c::AbstractChart)
    Base.depwarn(
        "`getChartLegend` is deprecated: use `getLegendPos`, `getLegendOverlay`, " *
        "`getLegendShapeProps` or `getLegendTextProps`.",
        :getChartLegend,
    )
    return _legend_node(_doc(c))
end

const _LEGEND_POS = Dict(
    "bottom" => :b,
    "top" => :t,
    "start" => :l,
    "end" => :r,
    "top-end" => :tr,
    "top-start" => :tl,
    "bottom-start" => :bl,
    "bottom-end" => :br,
)

"""
    getLegendPos(c) -> Union{Nothing,Symbol}

`:b`, `:t`, `:l`, `:r` or `:tr`, and the other corners `:tl`, `:bl`, `:br`; `nothing` without a legend.
LibreOffice keeps a corner as a custom position: the corner given is the quarter of the chart the
legend is in.
"""
function getLegendPos(c::AbstractChart)
    return _maybe(_legend_node(_doc(c))) do n
        if _get(n, "style:legend-expansion") == "custom"
            x = _cm_value(_get(n, "svg:x"))
            y = _cm_value(_get(n, "svg:y"))
            if x !== nothing && y !== nothing
                w, h = _chart_size(c)
                return y < h / 2 ? (x < w / 2 ? :tl : :tr) : (x < w / 2 ? :bl : :br)
            end
        end
        return get(_LEGEND_POS, something(_get(n, "chart:legend-position"), "end"), :r)
    end
end
function _cm_value(s)
    return if s === nothing
        nothing
    else
        (
            m=match(r"^(-?[\d.]+)cm$", s);
            m === nothing ? nothing : parse(Float64, m.captures[1])
        )
    end
end

"""
    getChartDispBlanksAs(c) -> Union{Nothing,Symbol}

How the chart plots empty cells in its data: `:gap` leaves a gap, `:zero` plots them as zero, and
`:span` joins the points on either side. `nothing` when it isn't set. Set it with
[`setChartDispBlanksAs`](@ref).
"""
function getChartDispBlanksAs(c::AbstractChart)
    doc = _doc(c)
    v = get(_style(doc, _plot_area(doc)), "chart:treat-empty-cells", nothing)
    return v === nothing ? nothing : findfirst(==(v), _EMPTY_CELLS)
end

# A chart's size in cm: its object's page (`chart:chart`'s svg:width and svg:height, on which its
# custom positions are), else its frame's.
function _chart_size(c::AbstractChart)
    f = _frame(c)
    ch = match(r"<chart:chart\b[^>]*>", _object_text(f))
    if ch !== nothing
        w = _cm_value(_attr(ch.match, "svg:width"))
        h = _cm_value(_attr(ch.match, "svg:height"))
        w !== nothing && h !== nothing && return (w, h)
    end
    if isempty(f.xml) && f.ws.frames !== nothing
        for fe in values(f.ws.frames), img in fe.added
            img.object == c.name && return (img.width, img.height)
        end
    end
    return (
        something(_attr_cm(f.xml, "svg:width"), 16.0),
        something(_attr_cm(f.xml, "svg:height"), 9.0),
    )
end

"""
    getLegendOverlay(c) -> Union{Nothing,Bool}

Whether the legend may overlap the plot area (LibreOffice's `loext:overlay`).
"""
function getLegendOverlay(c::AbstractChart)
    return _maybe(n -> _get(n, "loext:overlay") == "true", _legend_node(_doc(c)))
end

"""
    getLegendShapeProps(c) -> Union{Nothing,DrawingShapeProps}
    getLegendTextProps(c) -> Union{Nothing,DrawingText}
"""
function getLegendShapeProps(c::AbstractChart)
    return (doc=_doc(c); _maybe(n -> _shape(_style(doc, n)), _legend_node(doc)))
end
getLegendTextProps(c::AbstractChart) = (doc=_doc(c); _txpr(doc, _legend_node(doc)))

"""
    getLegendEntryDeleted(c, i) -> Union{Nothing,Bool}

Whether legend entry `i` is hidden (LibreOffice's `loext:hide-legend`): series `i`'s, or on a pie or
doughnut chart, whose legend shows its points, point `i`'s.
"""
function getLegendEntryDeleted(c::AbstractChart, i::Integer)
    doc = _doc(c)
    _get(doc.chart, "chart:class") in ("chart:circle", "chart:ring") ||
        return _bool(_get(_series_node(doc, i), "loext:hide-legend"))
    i >= 1 || throw(ODSError("Legend entries are numbered from 1."))
    k = 0
    for p in _children(_series_node(doc, 1), "chart:data-point")
        k += _repeated(_get(p, "chart:repeated"))
        k >= i && return _bool(_get(p, "loext:hide-legend"))
    end
    return nothing
end

"""
    getPlotAreaShapeProps(c) -> Union{Nothing,DrawingShapeProps}
    getChartSpaceShapeProps(c) -> Union{Nothing,DrawingShapeProps}
    getChartSpaceTextProps(c) -> Union{Nothing,DrawingText}

The plot area's fill and border (LibreOffice's wall), and the chart's background and text defaults.
"""
function getPlotAreaShapeProps(c::AbstractChart)
    return (doc=_doc(c); _maybe(n -> _shape(_style(doc, n)), _wall_node(doc)))
end
getChartSpaceShapeProps(c::AbstractChart) = (doc=_doc(c); _shape(_style(doc, doc.chart)))
getChartSpaceTextProps(c::AbstractChart) = (doc=_doc(c); _txpr(doc, doc.chart))

#
# Series, points, markers and labels
#

function _series_node(doc::_ChartDoc, i::Integer)
    s = _series_nodes(doc)
    1 <= i <= length(s) ||
        throw(ODSError("The chart has $(length(s)) series; there is no series $i."))
    return s[i]
end

"""
    getSeriesShapeProps(c, i) -> Union{Nothing,DrawingShapeProps}
    getSeriesLabelTextProps(c, i) -> Union{Nothing,DrawingText}

Series `i`'s fill and line, and its data labels' text properties.
"""
function getSeriesShapeProps(c::AbstractChart, i::Integer)
    return (doc=_doc(c); _shape(_style(doc, _series_node(doc, i))))
end
function getSeriesLabelTextProps(c::AbstractChart, i::Integer)
    return (doc=_doc(c); _txpr(doc, _series_node(doc, i)))
end

const _SYMBOLS = Dict(
    "square" => :square,
    "diamond" => :diamond,
    "circle" => :circle,
    "x" => :x,
    "plus" => :plus,
    "asterisk" => :star,
    "arrow-up" => :triangle,
    "horizontal-bar" => :dash,
    "arrow-right" => :dot,
    "arrow-down" => :arrowDown,
    "arrow-left" => :arrowLeft,
    "bow-tie" => :bowTie,
    "hourglass" => :hourglass,
    "star" => :loStar,
    "vertical-bar" => :vBar,
)

function _marker(doc::_ChartDoc, n, si::Int, pi::Union{Nothing,Int})
    d = _style(doc, n)
    t = get(d, "chart:symbol-type", nothing)
    t === nothing && return nothing
    sym = if t == "none"
        :none
    elseif t == "automatic"
        :auto
    elseif t == "named-symbol"
        get(_SYMBOLS, get(d, "chart:symbol-name", ""), :auto)
    else
        :picture
    end
    w = _pt(get(d, "chart:symbol-width", nothing))
    return ChartMarker(
        si, pi, sym, w === nothing ? nothing : round(Int, w), _shape(d), nothing
    )
end

"""
    getSeriesMarker(c, i) -> Union{Nothing,ChartMarker}

Series `i`'s symbol, or `nothing` when its style sets none (LibreOffice's default for the chart type).
"""
function getSeriesMarker(c::AbstractChart, i::Integer)
    return (doc=_doc(c); _marker(doc, _series_node(doc, i), i - 1, nothing))
end

"""
    getSeriesGroup(c, i) -> ChartGroup
    getGroupAxes(c, g) -> Vector{ChartAxis}
    getSeriesAxes(c, i) -> Vector{ChartAxis}

The group series `i` is in, and the axes of a group or a series (none for a pie or doughnut).
"""
function getSeriesGroup(c::AbstractChart, i::Integer)
    return (
        doc=_doc(c);
        s=_series_node(doc, i);
        ChartGroup(_series_tag(doc, s), _series_axids(s), nothing)
    )
end
function getGroupAxes(c::AbstractChart, g::ChartGroup)
    g.kind in (:pieChart, :pie3DChart, :doughnutChart, :ofPieChart) && return ChartAxis[]
    axes = _axes(_doc(c))
    return [
        a for a in axes if a.axid in g.axids ||
            (a.axid == 1 && 3 in g.axids && !any(b -> b.axid == 3, axes)) ||
            a.axid == 5
    ]
end
getSeriesAxes(c::AbstractChart, i::Integer) = getGroupAxes(c, getSeriesGroup(c, i))

# A series' points with their own styles: (index from 0, the element), `chart:repeated` expanded.
function _points(doc::_ChartDoc, s)
    out = Tuple{Int,Any}[]
    k = 0
    for p in _children(s, "chart:data-point")
        n = _repeated(_get(p, "chart:repeated"))
        if _get(p, "chart:style-name") !== nothing
            for j in 0:(n - 1)
                push!(out, (k + j, p))
            end
        end
        k += n
    end
    return out
end

"""
    getSeriesDataPoints(c, i) -> Vector{ChartDataPoint}
    getSeriesDataPoint(c, i, point) -> Union{Nothing,ChartDataPoint}

The points of series `i` that have their own style (`point` counts from 1; `idx` from 0).
"""
function getSeriesDataPoints(c::AbstractChart, i::Integer)
    return (
        doc=_doc(c);
        [
            ChartDataPoint(i - 1, k, nothing, nothing, p) for
            (k, p) in _points(doc, _series_node(doc, i))
        ]
    )
end
function getSeriesDataPoint(c::AbstractChart, i::Integer, point::Integer)
    doc = _doc(c)
    for (k, p) in _points(doc, _series_node(doc, i))
        k == point - 1 && return ChartDataPoint(i - 1, k, nothing, nothing, p)
    end
    return nothing
end

"""
    getDataPointShapeProps(c, d::ChartDataPoint) -> Union{Nothing,DrawingShapeProps}
    getDataPointMarker(c, d::ChartDataPoint) -> Union{Nothing,ChartMarker}
"""
function getDataPointShapeProps(c::AbstractChart, d::ChartDataPoint)
    return (doc=_doc(c); _shape(_style(doc, d.raw)))
end
function getDataPointMarker(c::AbstractChart, d::ChartDataPoint)
    return (doc=_doc(c); _marker(doc, d.raw, d.series_idx, d.idx))
end

const _LABEL_POS = Dict(
    "avoid-overlap" => :bestFit,
    "center" => :ctr,
    "top" => :t,
    "bottom" => :b,
    "left" => :l,
    "right" => :r,
    "inside" => :inEnd,
    "outside" => :outEnd,
    "near-origin" => :inBase,
)

"""
    getSeriesDataLabels(c, i) -> Vector{ChartDataLabel}
    getSeriesDataLabel(c, i, point) -> Union{Nothing,ChartDataLabel}

The points of series `i` whose labels differ from the series': those with custom text (a
`chart:data-label`), and those whose style turns every label part off (`delete`).
"""
function getSeriesDataLabels(c::AbstractChart, i::Integer)
    doc = _doc(c)
    out = ChartDataLabel[]
    for (k, p) in _points(doc, _series_node(doc, i))
        d = _style(doc, p)
        custom = !isempty(_children(p, "chart:data-label"))
        off =
            get(d, "chart:data-label-number", "") == "none" &&
            get(d, "chart:data-label-text", "") == "false" &&
            get(d, "loext:data-label-series", get(d, "chart:data-label-series", "false")) ==
            "false" &&
            get(d, "chart:data-label-symbol", "false") == "false"
        (custom || off) && push!(out, ChartDataLabel(i - 1, k, off && !custom, p))
    end
    return out
end
function getSeriesDataLabel(c::AbstractChart, i::Integer, point::Integer)
    return (
        ls=getSeriesDataLabels(c, i);
        k=findfirst(l -> l.idx == point - 1, ls);
        k === nothing ? nothing : ls[k]
    )
end

"""
    getDataLabelTextProps(c, d) / getDataLabelShapeProps(c, d) / getDataLabelText(c, d)
    getDataLabelPosition(c, d) / getDataLabelOffset(c, d)

A point's label: its text properties, fill and border, custom text (custom label fields), placement
(`:bestFit`, `:ctr`, `:t`, `:b`, `:l`, `:r`, `:inEnd`, `:outEnd`, `:inBase`) and offset (`nothing`: ODF
has no offsets). `getDataLabelPosition(c, i; point)` gives a series' or a point's position: see
[`setDataLabelPosition`](@ref).
"""
function getDataLabelTextProps(c::AbstractChart, d::ChartDataLabel)
    return (doc=_doc(c); _txpr(doc, d.raw))
end
function getDataLabelShapeProps(c::AbstractChart, d::ChartDataLabel)
    return (
        doc=_doc(c);
        l=get(_children(d.raw, "chart:data-label"), 1, nothing);
        _maybe(n -> _shape(_style(doc, n)), l)
    )
end
function getDataLabelText(c::AbstractChart, d::ChartDataLabel)
    return (
        doc=_doc(c);
        l=get(_children(d.raw, "chart:data-label"), 1, nothing);
        _drawing_text(doc, l)
    )
end
function getDataLabelPosition(c::AbstractChart, d::ChartDataLabel)
    return (
        doc=_doc(c);
        p=get(_style(doc, d.raw), "chart:label-position", nothing);
        p === nothing ? nothing : get(_LABEL_POS, p, nothing)
    )
end
getDataLabelOffset(::AbstractChart, ::ChartDataLabel) = nothing

"""
    getLabelFlag(c, i, flag) -> Union{Nothing,Bool}

Whether series `i`'s labels show `flag`: `:value`, `:percent`, `:categoryName`, `:seriesName` or
`:legendKey`; `nothing` when its style doesn't say. LibreOffice has no bubble-size labels:
`:bubbleSize` is always `nothing`.
"""
function getLabelFlag(c::AbstractChart, i::Integer, flag::Symbol)
    doc = _doc(c)
    d = _style(doc, _series_node(doc, i))
    if flag in (:value, :percent)
        n = get(d, "chart:data-label-number", nothing)
        n === nothing && return nothing
        return if flag === :value
            n in ("value", "value-and-percentage")
        else
            n in ("percentage", "value-and-percentage")
        end
    end
    k = if flag === :categoryName
        "chart:data-label-text"
    elseif flag === :seriesName
        "loext:data-label-series"
    elseif flag === :legendKey
        "chart:data-label-symbol"
    elseif flag === :bubbleSize
        nothing
    else
        throw(
            ODSError(
                "Unknown label flag `:$flag`: use :value, :percent, :categoryName, :seriesName, :legendKey or :bubbleSize.",
            ),
        )
    end
    k == "loext:data-label-series" && !haskey(d, k) && (k = "chart:data-label-series")      # ODF 1.4's name (LibreOffice 26)
    return k === nothing ? nothing : _bool(get(d, k, nothing))
end

#
# The cascade
#

function _cascade(f, doc::_ChartDoc, c::AbstractChart, i::Integer, point, kind::Symbol)
    s = _series_node(doc, i)
    chain = FormatSite[]
    if point !== nothing
        for (k, p) in _points(doc, s)
            k == point - 1 || continue
            push!(chain, FormatSite(:point, kind, nothing, _style(doc, p)))
        end
    end
    push!(chain, FormatSite(:series, kind, nothing, _style(doc, s)))
    for site in chain
        v = f(site.props)
        v === nothing || return (v, site, chain)
    end
    return (nothing, nothing, chain)
end

"""
    getSeriesFill(c, i; point = nothing) -> Effective{DrawingFill}
    getSeriesLine(c, i; point = nothing) -> Effective{DrawingLine}
    getMarkerFill(c, i, point) -> Effective{DrawingFill}

The fill or line series `i` (or one of its points) is drawn with, found through LibreOffice's cascade:
the point's style, then the series'. LibreOffice draws a symbol in its series' colours, so a marker's
fill is the series' fill.
"""
function getSeriesFill(c::AbstractChart, i::Integer; point=nothing)
    v, site, chain = _cascade(_fill, _doc(c), c, i, point, :shape)
    return Effective{DrawingFill}(v, site, chain)
end
function getSeriesLine(c::AbstractChart, i::Integer; point=nothing)
    v, site, chain = _cascade(_line, _doc(c), c, i, point, :shape)
    return Effective{DrawingLine}(v, site, chain)
end
getMarkerFill(c::AbstractChart, i::Integer, point::Integer) = getSeriesFill(c, i; point)

# A point's own style (point from 1), or nothing.
function _point_props(doc::_ChartDoc, s, point::Integer)
    for (k, p) in _points(doc, s)
        k == point - 1 && return _style(doc, p)
    end
    return nothing
end

"""
    getSeriesExplosion(c, i; point = nothing) -> Union{Nothing,Int}

How far a pie or doughnut series (or one of its points, from 1) is pulled out, in percent of the
radius, as [`setSeriesExplosion`](@ref) sets it: the point's own, else the series'. `nothing`
when it isn't set.
"""
function getSeriesExplosion(c::AbstractChart, i::Integer; point=nothing)
    doc = _doc(c)
    s = _series_node(doc, i)
    for d in (point === nothing ? nothing : _point_props(doc, s, point), _style(doc, s))
        d === nothing && continue
        v = get(d, "chart:pie-offset", nothing)
        v === nothing || return something(tryparse(Int, v), 0)
    end
    return nothing
end

"""
    getAxisLabelArrangement(c, ax) -> NamedTuple

An axis' label options as [`setAxisLabelArrangement`](@ref) sets them: `stagger` (`:odd`, `:even`,
`:none`), whether labels may `overlap`, and whether they may break into lines (`breakText`); each
`nothing` when it isn't set.
"""
function getAxisLabelArrangement(c::AbstractChart, ax)
    d = _axis_style(c, ax)
    a = get(d, "chart:label-arrangement", nothing)
    stagger = if a == "stagger-odd"
        :odd
    elseif a == "stagger-even"
        :even
    elseif a == "side-by-side"
        :none
    else
        nothing
    end
    flag(k) = (v=get(d, k, nothing); v === nothing ? nothing : v == "true")
    return (
        stagger=stagger,
        overlap=flag("chart:text-overlap"),
        breakText=flag("text:line-break"),
    )
end

"""
    getLabelDeleted(c, i, point) -> Bool

Whether point `point` (from 1) of series `i` shows no label, as [`setLabelDeleted`](@ref) sets it.
"""
function getLabelDeleted(c::AbstractChart, i::Integer, point::Integer)
    doc = _doc(c)
    d = _point_props(doc, _series_node(doc, i), point)
    d === nothing && return false
    return get(d, "chart:data-label-number", nothing) == "none" &&
           all(
               k -> get(d, k, nothing) == "false",
               ("chart:data-label-text", "chart:data-label-symbol"),
           ) &&
           get(d, "loext:data-label-series", get(d, "chart:data-label-series", nothing)) ==
           "false"   # (ODF 1.4's name: LibreOffice 26)
end

"""
    getLabelTextProp(c, i, field) -> Effective

One text property of series `i`'s labels (a field of [`DrawingRunProps`](@ref): `:size`, `:bold`,
`:italic`, `:fill`…), from the series' style, else the chart's.
"""
function getLabelTextProp(c::AbstractChart, i::Integer, field::Symbol)
    field in fieldnames(DrawingRunProps) || throw(
        ODSError(
            "`$field` is not a text property; use one of $(join(fieldnames(DrawingRunProps)[1:end-1], ", ")).",
        ),
    )
    doc = _doc(c)
    chain = [
        FormatSite(:series, :text, nothing, _style(doc, _series_node(doc, i))),
        FormatSite(:chartspace, :text, nothing, _style(doc, doc.chart)),
    ]
    for site in chain
        rp = _runprops(site.props)
        rp === nothing && continue
        v = getfield(rp, field)
        v === nothing || return Effective{typeof(v)}(v, site, chain)
    end
    return Effective{Any}(nothing, nothing, chain)
end

#
# Trendlines and error bars
#

# Trendline kinds as `addSeriesTrendline` takes them and as ODF writes them, and back (derived, as `_CAPS`).
const _TREND_ODF = Dict(
    :linear => "linear",
    :log => "logarithmic",
    :exp => "exponential",
    :power => "power",
    :poly => "polynomial",
    :movingAvg => "moving-average",
)
const _REG = Dict(v => k for (k, v) in _TREND_ODF)
# (`_UNDER` and `_LEGEND_POS` are not the setters' tables turned round: the getters read the underline's
# style only, and corners the setter writes as custom positions.)

"""
    getSeriesTrendlines(c, i) -> Vector{ChartTrendline}
    getTrendlineShapeProps(c, t) / getTrendlineLabelText(c, t) / getTrendlineLabelTextProps(c, t) / getTrendlineLabelShapeProps(c, t)

Series `i`'s trendlines (`chart:regression-curve`), their line, and their equation's text and
formatting.
"""
function getSeriesTrendlines(c::AbstractChart, i::Integer)
    doc = _doc(c)
    out = ChartTrendline[]
    for (k, r) in enumerate(_children(_series_node(doc, i), "chart:regression-curve"))
        d = _style(doc, r)
        eq = get(_children(r, "chart:equation"), 1, nothing)
        force = get(d, "chart:regression-force-intercept", "false") == "true"
        push!(
            out,
            ChartTrendline(
                i - 1,
                k,
                get(_REG, get(d, "chart:regression-type", "linear"), :linear),
                get(d, "chart:regression-name", nothing),
                _maybe(
                    x -> tryparse(Int, x), get(d, "chart:regression-max-degree", nothing)
                ),
                _maybe(x -> tryparse(Int, x), get(d, "chart:regression-period", nothing)),
                _num(
                    get(
                        d,
                        "loext:regression-extrapolate-forward",
                        get(d, "chart:regression-extrapolate-forward", nothing),
                    ),
                ),
                _num(
                    get(
                        d,
                        "loext:regression-extrapolate-backward",
                        get(d, "chart:regression-extrapolate-backward", nothing),
                    ),
                ),
                force ? _num(get(d, "chart:regression-intercept-value", nothing)) : nothing,
                eq === nothing ? nothing : _get(eq, "chart:display-r-square") == "true",
                eq === nothing ? nothing : _get(eq, "chart:display-equation") == "true",
                r,
            ),
        )
    end
    return out
end
function getTrendlineShapeProps(c::AbstractChart, t::ChartTrendline)
    return (doc=_doc(c); _shape(_style(doc, t.raw)))
end
_equation(t::ChartTrendline) = get(_children(t.raw, "chart:equation"), 1, nothing)
function getTrendlineLabelText(c::AbstractChart, t::ChartTrendline)
    return (
        doc=_doc(c);
        _maybe(
            n -> isempty(_children(n, "text:p")) ? nothing : _drawing_text(doc, n),
            _equation(t),
        )
    )
end
function getTrendlineLabelTextProps(c::AbstractChart, t::ChartTrendline)
    return (doc=_doc(c); _txpr(doc, _equation(t)))
end
function getTrendlineLabelShapeProps(c::AbstractChart, t::ChartTrendline)
    return (doc=_doc(c); _maybe(n -> _shape(_style(doc, n)), _equation(t)))
end

# Error bar types as `setSeriesErrorBars` takes them and as ODF writes them, and back, with the variance
# read as a standard deviation.
const _ERR_ODF = Dict(
    :fixed => "constant",
    :percent => "percentage",
    :stdDev => "standard-deviation",
    :stdErr => "standard-error",
    :range => "cell-range",
)
const _ERRCAT = merge(Dict(v => k for (k, v) in _ERR_ODF), Dict("variance" => :stdDev))

"""
    getSeriesErrorBars(c, i) -> Vector{ChartErrorBars}
    getErrorBarsShapeProps(c, e) -> Union{Nothing,DrawingShapeProps}
    getErrorBarsCustomRefs(c, e) -> (plus, minus)

Series `i`'s error bars (`chart:error-indicator`), their line, and the cells of error bars from
cell ranges (as [`ChartRef`](@ref)s).
"""
function getSeriesErrorBars(c::AbstractChart, i::Integer)
    doc = _doc(c)
    out = ChartErrorBars[]
    for (k, e) in enumerate(_children(_series_node(doc, i), "chart:error-indicator"))
        d = _style(doc, e)
        up = get(d, "chart:error-upper-indicator", "true") == "true"
        lo = get(d, "chart:error-lower-indicator", "true") == "true"
        cat = get(d, "chart:error-category", "none")
        val = if cat == "percentage"
            _num(get(d, "chart:error-percentage", nothing))
        elseif cat == "constant"
            _num(get(d, "chart:error-upper-limit", nothing))
        elseif cat == "standard-deviation"
            _num(get(d, "loext:std-weight", nothing))
        else
            nothing
        end
        push!(
            out,
            ChartErrorBars(
                i - 1,
                k,
                _maybe(Symbol, _get(e, "chart:dimension")),
                if up && lo
                    :both
                elseif up
                    :plus
                else
                    :minus
                end,
                get(_ERRCAT, cat, Symbol(cat)),
                val,
                nothing,
                e,
            ),
        )
    end
    return out
end
function getErrorBarsShapeProps(c::AbstractChart, e::ChartErrorBars)
    return (doc=_doc(c); _shape(_style(doc, e.raw)))
end
function getErrorBarsCustomRefs(c::AbstractChart, e::ChartErrorBars)
    doc = _doc(c)
    d = _style(doc, e.raw)
    return (
        plus=_chart_ref(c.package, get(d, "chart:error-upper-range", nothing)),
        minus=_chart_ref(c.package, get(d, "chart:error-lower-range", nothing)),
    )
end

#
# Groups: lines and bars LibreOffice has (or hasn't)
#

"""
    getGroupDropLines(c, g) / getGroupHiLowLines(c, g) / getGroupSeriesLines(c, g) -> Nothing

Always `nothing`: LibreOffice has no drop lines or series lines, and a stock chart's high-low lines are
its series'.
"""
getGroupDropLines(::AbstractChart, ::ChartGroup) = nothing
getGroupHiLowLines(::AbstractChart, ::ChartGroup) = nothing
getGroupSeriesLines(::AbstractChart, ::ChartGroup) = nothing

"""
    getGroupUpDownBars(c, g) -> Union{Nothing,ChartUpDownBars}
    getUpBarShapeProps(c, b) / getDownBarShapeProps(c, b)

A stock group's candle bodies (LibreOffice's Japanese candlesticks), and the fill and line of rising and
falling ones (`chart:stock-gain-marker`, `chart:stock-loss-marker`).
"""
function getGroupUpDownBars(c::AbstractChart, g::ChartGroup)
    g.kind === :stockChart || return nothing
    doc = _doc(c)
    pa = _plot_area(doc)
    get(_style(doc, pa), "chart:japanese-candle-stick", "false") == "true" || return nothing
    return ChartUpDownBars(g, nothing, nothing)
end
function _stock_marker(c::AbstractChart, tag::String)
    return (
        doc=_doc(c);
        pa=_plot_area(doc);
        n=get(_children(pa, tag), 1, nothing);
        _maybe(x -> _shape(_style(doc, x)), n)
    )
end
function getUpBarShapeProps(c::AbstractChart, ::ChartUpDownBars)
    return _stock_marker(c, "chart:stock-gain-marker")
end
function getDownBarShapeProps(c::AbstractChart, ::ChartUpDownBars)
    return _stock_marker(c, "chart:stock-loss-marker")
end

# A group's gap width and overlap are kept on its y axis's style.
function _group_axis_style(doc::_ChartDoc, g::ChartGroup)
    return (
        n=_axis_node(doc, 3 in g.axids ? 4 : 2);
        n === nothing ? Dict{String,String}() : _style(doc, n)
    )
end

"""
    getGroupGapWidth(c, g) -> Union{Nothing,Int}
    getGroupOverlap(c, g) -> Union{Nothing,Int}

A bar group's gap width and overlap, in percent.
"""
function getGroupGapWidth(c::AbstractChart, g::ChartGroup)
    return _maybe(
        x -> tryparse(Int, x),
        get(_group_axis_style(_doc(c), g), "chart:gap-width", nothing),
    )
end
function getGroupOverlap(c::AbstractChart, g::ChartGroup)
    return _maybe(
        x -> tryparse(Int, x), get(_group_axis_style(_doc(c), g), "chart:overlap", nothing)
    )
end

"""
    getGroupLabelTextProps(c, g) -> Union{Nothing,DrawingText}

LibreOffice has no group level: the text properties of the group's first series' labels.
"""
function getGroupLabelTextProps(c::AbstractChart, g::ChartGroup)
    doc = _doc(c)
    for s in _series_nodes(doc)
        ChartGroup(_series_tag(doc, s), _series_axids(s), nothing) == g &&
            return _txpr(doc, s)
    end
    return nothing
end
