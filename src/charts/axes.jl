# A chart's axes: XLSX.jl's axis getters on LibreOffice's `chart:axis` elements and
# their styles. Axes are numbered as XLSX.jl's selectors name them: 1 primary x, 2 primary y,
# 3 secondary x, 4 secondary y, 5 z.

const _AXIDS = Dict(
    "primary-x" => 1,
    "primary-y" => 2,
    "secondary-x" => 3,
    "secondary-y" => 4,
    "primary-z" => 5,
)

function _axis_id(n)
    nm = _get(n, "chart:name")
    nm !== nothing && haskey(_AXIDS, nm) && return _AXIDS[nm]
    d = _get(n, "chart:dimension")
    return if d == "x"
        1
    elseif d == "y"
        2
    else
        5
    end
end

function _axis_node(doc::_ChartDoc, axid::Int)
    pa = _plot_area(doc)
    pa === nothing && return nothing
    for ax in _children(pa, "chart:axis")
        _axis_id(ax) == axid && return ax
    end
    return nothing
end

function _axes(doc::_ChartDoc)
    pa = _plot_area(doc)
    pa === nothing && return ChartAxis[]
    class = something(_get(doc.chart, "chart:class"), "")
    xy = class in ("chart:scatter", "chart:bubble")
    swapped = get(_style(doc, pa), "chart:vertical", "false") == "true"        # a bar chart's: categories on the left
    out = ChartAxis[]
    for ax in _children(pa, "chart:axis")
        id = _axis_id(ax)
        d = _style(doc, ax)
        x = id in (1, 3)
        kind = if id == 5
            :serAx
        elseif !x || xy
            :valAx
        elseif _get(ax, "chartooo:axis-type") == "date"
            :dateAx
        else
            :catAx
        end
        pos = if id == 5
            nothing
        elseif x
            (swapped ? (id == 1 ? :l : :r) : (id == 1 ? :b : :t))
        else
            (swapped ? (id == 2 ? :b : :t) : (id == 2 ? :l : :r))
        end
        cross = if id == 1
            2
        elseif id == 2
            1
        elseif id == 3
            4
        elseif id == 4
            3
        else
            nothing
        end
        push!(
            out,
            ChartAxis(kind, id, pos, cross, get(d, "chart:visible", "true") == "false", ax),
        )
    end
    return out
end

const AxisRef = Union{ChartAxis,Symbol,Integer}

"""
    getChartAxes(c::AbstractChart) -> Vector{ChartAxis}
    getChartAxes(c::AbstractChart, role) -> Vector{ChartAxis}

The chart's axes (hidden ones too), or those of a role: `:category`, `:value`, `:date`, `:series`.
"""
getChartAxes(c::AbstractChart) = _axes(_doc(c))
function getChartAxes(c::AbstractChart, role::Symbol)
    k = if role === :category
        :catAx
    elseif role === :value
        :valAx
    elseif role === :date
        :dateAx
    elseif role === :series
        :serAx
    else
        throw(ODSError("Unknown axis role `:$role`: use :category, :value, :date or :series."))
    end
    return [a for a in getChartAxes(c) if a.kind === k]
end

"""
    getChartAxis(c::AbstractChart, which::Symbol) -> ChartAxis
    getChartAxis(c::AbstractChart, axid::Integer) -> ChartAxis

One axis: `:x`, `:y`, `:x2`, `:y2` or `:z` (as drawn: a bar chart's `:x` is its value axis, along the
bottom), a role that names one axis, or its number.
"""
function getChartAxis(c::AbstractChart, which::Symbol)
    axes = getChartAxes(c)
    if which in (:x, :y, :x2, :y2, :z)
        which === :z && return _only_axis(filter(a -> a.axid == 5, axes), which)
        horiz = which in (:x, :x2)
        primary = which in (:x, :y)
        return _only_axis(
            filter(
                a ->
                    a.axid != 5 && (a.pos in (:b, :t)) == horiz && (a.axid <= 2) == primary,
                axes,
            ),
            which,
        )
    end
    return _only_axis(getChartAxes(c, which), which)
end
function getChartAxis(c::AbstractChart, axid::Integer)
    return _only_axis(filter(a -> a.axid == axid, getChartAxes(c)), axid)
end
getChartAxis(::AbstractChart, a::ChartAxis) = a
function _only_axis(v, which)
    isempty(v) && throw(ODSError("The chart has no axis `$which`."))
    length(v) > 1 && throw(
        ODSError(
            "The chart has $(length(v)) axes `$which`; name one with :x, :y, :x2, :y2, :z or its number.",
        ),
    )
    return v[1]
end

function _axis(c::AbstractChart, ax::AxisRef)
    return (doc=_doc(c); a=getChartAxis(c, ax); (doc, _axis_node(doc, a.axid), a))
end
_axis_style(c::AbstractChart, ax::AxisRef) = ((doc, n, _)=_axis(c, ax); _style(doc, n))

"""
    getAxisShapeProps(c, ax) / getAxisTextProps(c, ax)

An axis's line, and its labels' text properties.
"""
getAxisShapeProps(c::AbstractChart, ax::AxisRef) = _shape(_axis_style(c, ax))
getAxisTextProps(c::AbstractChart, ax::AxisRef) = ((doc, n, _)=_axis(c, ax); _txpr(doc, n))

_axis_title_node(n) = get(_children(n, "chart:title"), 1, nothing)

"""
    getAxisTitle(c, ax) -> Union{Nothing,String}
    getAxisTitleText(c, ax) -> Union{Nothing,DrawingText}
    getAxisTitleTextProps(c, ax) -> Union{Nothing,DrawingText}
    getAxisTitleRef(c, ax) / getAxisTitleRange(c, ax) -> Nothing

An axis's title: its text, as rich text, and its text properties. LibreOffice's titles can't follow a
cell: the reference is always `nothing`.
"""
function getAxisTitle(c::AbstractChart, ax::AxisRef)
    return ((_, n, _)=_axis(c, ax); _maybe(_text, _axis_title_node(n)))
end
function getAxisTitleText(c::AbstractChart, ax::AxisRef)
    return ((doc, n, _)=_axis(c, ax); _drawing_text(doc, _axis_title_node(n)))
end
function getAxisTitleTextProps(c::AbstractChart, ax::AxisRef)
    return ((doc, n, _)=_axis(c, ax); _txpr(doc, _axis_title_node(n)))
end
getAxisTitleRef(c::AbstractChart, ax::AxisRef) = (getChartAxis(c, ax); nothing)
getAxisTitleRange(c::AbstractChart, ax::AxisRef) = (getChartAxis(c, ax); nothing)

"""
    getAxisGridlines(c, ax; minor = false) -> Union{Nothing,DrawingShapeProps}

An axis's major (or minor) gridlines' line, or `nothing` when it has none.
"""
function getAxisGridlines(c::AbstractChart, ax::AxisRef; minor::Bool=false)
    doc, n, _ = _axis(c, ax)
    for g in _children(n, "chart:grid")
        if something(_get(g, "chart:class"), "major") == (minor ? "minor" : "major")
            return something(
                _shape(_style(doc, g)),
                DrawingShapeProps(nothing, nothing, nothing, nothing, nothing),
            )
        end
    end
    return nothing
end

"""
    getAxisPartner(c, ax) -> Union{Nothing,ChartAxis}

The axis an axis crosses.
"""
function getAxisPartner(c::AbstractChart, ax::AxisRef)
    return (
        a=getChartAxis(c, ax);
        axes=getChartAxes(c);
        k=findfirst(b -> b.axid == a.crossax, axes);
        k === nothing ? nothing : axes[k]
    )
end

"""
    getAxisNumberFormatCode(c, ax) -> Union{Nothing,String}
    getAxisNumberFormatLinked(c, ax) -> Union{Nothing,Bool}

An axis's number format, as a format code, and whether it follows its source cells'.
"""
function getAxisNumberFormatCode(c::AbstractChart, ax::AxisRef)
    doc, n, _ = _axis(c, ax)
    ds = get(_style(doc, n), "style:data-style-name", nothing)
    ds === nothing && return nothing
    m = _chart_data_style(doc.text, ds)
    m === nothing && return nothing
    return _mapped_style_code(m, n -> something(_chart_data_style(doc.text, n), "<x/>"))
end

# The XML of data style `name` in a chart object's text, or `nothing`.
function _chart_data_style(text::AbstractString, name::AbstractString)
    m = match(
        Regex(
            "<number:[a-z-]+-style style:name=\"" *
            _rx_escape(name) *
            "\".*?</number:[a-z-]+-style>",
            "s",
        ),
        text,
    )
    return m === nothing ? nothing : m.match
end
_rx_escape(s::AbstractString) = replace(s, r"[\\^$.|?*+()\[\]{}]" => s"\\\0")
function getAxisNumberFormatLinked(c::AbstractChart, ax::AxisRef)
    return _bool(get(_axis_style(c, ax), "chart:link-data-style-to-source", nothing))
end

function _ticks(d::Dict{String,String}, which::String)
    i = get(d, "chart:tick-marks-$which-inner", nothing)
    o = get(d, "chart:tick-marks-$which-outer", nothing)
    # absent: LibreOffice's defaults, major ticks outside, no minor ticks
    i === nothing && o === nothing && return which == "major" ? :out : :none
    i = i == "true"
    o = o == "true"
    return if i && o
        :cross
    elseif i
        :in
    elseif o
        :out
    else
        :none
    end
end

"""
    getAxisMajorTickMark(c, ax) / getAxisMinorTickMark(c, ax) -> Union{Nothing,Symbol}

`:cross`, `:in`, `:out` or `:none`.
"""
getAxisMajorTickMark(c::AbstractChart, ax::AxisRef) = _ticks(_axis_style(c, ax), "major")
getAxisMinorTickMark(c::AbstractChart, ax::AxisRef) = _ticks(_axis_style(c, ax), "minor")

"""
    getAxisTickLabelPos(c, ax) -> Union{Nothing,Symbol}

`:nextTo`, `:low` (outside start), `:high` (outside end) or `:none` (no labels).
"""
function getAxisTickLabelPos(c::AbstractChart, ax::AxisRef)
    d = _axis_style(c, ax)
    get(d, "chart:display-label", "true") == "false" && return :none
    p = get(d, "chart:axis-label-position", nothing)
    return if p === nothing
        :nextTo
    elseif p == "outside-start"
        :low
    elseif p == "outside-end"
        :high
    else
        :nextTo
    end
end

"""
    getAxisOrientation(c, ax) / getAxisMin(c, ax) / getAxisMax(c, ax) / getAxisLogBase(c, ax)

`:minMax` or `:maxMin` (reversed); the fixed minimum and maximum (`nothing`: automatic); 10 for a
logarithmic axis (LibreOffice's are base 10), else `nothing`.
"""
function getAxisOrientation(c::AbstractChart, ax::AxisRef)
    return if get(_axis_style(c, ax), "chart:reverse-direction", "false") == "true"
        :maxMin
    else
        :minMax
    end
end
function getAxisMin(c::AbstractChart, ax::AxisRef)
    return _num(get(_axis_style(c, ax), "chart:minimum", nothing))
end
function getAxisMax(c::AbstractChart, ax::AxisRef)
    return _num(get(_axis_style(c, ax), "chart:maximum", nothing))
end
function getAxisLogBase(c::AbstractChart, ax::AxisRef)
    return get(_axis_style(c, ax), "chart:logarithmic", "false") == "true" ? 10.0 : nothing
end

"""
    getAxisCrosses(c, ax) -> Union{Nothing,Symbol}
    getAxisCrossesAt(c, ax) -> Union{Nothing,Float64}

Where an axis crosses the axis it meets (`chart:axis-position`): `:min` (its start), `:max` (its end),
`:autoZero` (at 0), or at a value.
"""
function getAxisCrosses(c::AbstractChart, ax::AxisRef)
    p = get(_axis_style(c, ax), "chart:axis-position", nothing)
    return if p === nothing
        nothing
    elseif p == "start"
        :min
    elseif p == "end"
        :max
    elseif p == "0"
        :autoZero
    else
        nothing
    end
end
function getAxisCrossesAt(c::AbstractChart, ax::AxisRef)
    p = get(_axis_style(c, ax), "chart:axis-position", nothing)
    (p === nothing || p in ("start", "end", "0")) && return nothing
    return _num(p)
end

"""
    getAxisMajorUnit(c, ax) / getAxisMinorUnit(c, ax) -> Union{Nothing,Float64}

The interval between major ticks, and between minor ones (LibreOffice stores the number of minor
intervals in a major one).
"""
function getAxisMajorUnit(c::AbstractChart, ax::AxisRef)
    return _num(get(_axis_style(c, ax), "chart:interval-major", nothing))
end
function getAxisMinorUnit(c::AbstractChart, ax::AxisRef)
    d = _axis_style(c, ax)
    m = _num(get(d, "chart:interval-major", nothing))
    k = _num(get(d, "chart:interval-minor-divisor", nothing))
    return m === nothing || k === nothing || k == 0 ? nothing : m / k
end

"""
    getAxisLabelAlign(c, ax) / getAxisLabelOffset(c, ax) / getAxisMultiLevelLabels(c, ax) / getAxisCrossBetween(c, ax)

`nothing`: ODF has no label alignment, offset, multi-level switch or crossing rule for an axis.
"""
getAxisLabelAlign(c::AbstractChart, ax::AxisRef) = (getChartAxis(c, ax); nothing)
getAxisLabelOffset(c::AbstractChart, ax::AxisRef) = (getChartAxis(c, ax); nothing)
getAxisMultiLevelLabels(c::AbstractChart, ax::AxisRef) = (getChartAxis(c, ax); nothing)
getAxisCrossBetween(c::AbstractChart, ax::AxisRef) = (getChartAxis(c, ax); nothing)
