# A clear error for a function given the other type of chart, as XLSX.jl gives. Each function with
# methods for `Chart` or for `ChartEx` (a histogram), but not both, gets a fallback for the other that says
# so, in place of a `MethodError`.

# What to use instead, where there is an equivalent.
const _OTHER_TYPE = Dict{Symbol,Symbol}(
    :getLabelPosition     => :getDataLabelPosition,
    :getChartAxisIds      => :getChartAxes,
    :getSeriesAxisIds     => :getSeriesAxes,
    :getSeriesData        => :getChartSeries,
    :getChartDataBlocks   => :getChartSeries,
)

function _throw_wrong_type(f::Symbol, c::AbstractChart)
    what = c isa ChartEx ? "`$f` isn't for histograms, and chart `$(c.name)` is one." :
                           "`$f` is for histograms, and chart `$(c.name)` isn't one."
    use = haskey(_OTHER_TYPE, f) ? " Use `$(_OTHER_TYPE[f])` instead." : ""
    throw(ODSError(what * use))
end

# Whether `f` has a method taking a `T` first. (A signature with type parameters is a `UnionAll`, unwrapped
# here by hand: `Base.unwrap_unionall` isn't public.)
_takes(f, T::Type) = any(methods(f)) do m
    sig = m.sig
    while sig isa UnionAll
        sig = sig.body
    end
    p = sig.parameters
    length(p) >= 2 && p[2] isa Type && T <: p[2]
end

# `all = true`: some of these functions are public but not exported, which `names` gives only from Julia
# 1.11. The internal ones start with `_`.
for name in names(@__MODULE__; all = true)
    (startswith(string(name), '_') || !Base.isidentifier(name) || !isdefined(@__MODULE__, name)) && continue
    f = getfield(@__MODULE__, name)
    f isa Function && parentmodule(f) === (@__MODULE__) || continue
    c, cx = _takes(f, Chart), _takes(f, ChartEx)
    c == cx && continue
    @eval $name(c::$(c ? ChartEx : Chart), args...; kwargs...) = _throw_wrong_type($(QuoteNode(name)), c)
end
