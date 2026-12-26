# Changing charts already made: their series' cells, deleting a series, moving a chart, its fills, its
# label positions and the copy of its data LibreOffice keeps (XLSX.jl's functions of the same names).

#
# A series' cells
#

# An XY or bubble series' x (and y) values are its `chart:domain`s; those it doesn't have are the first
# series' (LibreOffice writes shared ones on the first series only).
function _domain_addrs(o, p)
    return String[
        something(_tget(o, d, "table:cell-range-address"), "") for
        d in _tkids(o, p, "chart:domain")
    ]
end
function _xy_domains(o, i::Integer)
    ps = _tall(o, "chart:series")
    d = _domain_addrs(o, ps[i])
    return i == 1 ? d : _with_first_domains(d, _domain_addrs(o, ps[1]))
end
function _set_domains!(o, p, addrs)
    foreach(_check_xml_text, addrs)
    _tdelete_kids!(o, p, c -> XML.tag(c) == "chart:domain")
    return _tinsert!(
        o,
        p,
        1,
        (
            XML.Element("chart:domain"; Symbol("table:cell-range-address") => a) for
            a in addrs if !isempty(a)
        )...,
    )
end
# Before series `i`'s domains change or go: when it is the first, the series sharing its domains get
# their own copies. Returns the domains series `i` has now (its own or shared).
function _keep_shared_domains!(o, i::Integer)
    ps = _tall(o, "chart:series")
    d = _xy_domains(o, i)
    if i == 1
        for p in ps[2:end]
            own = _domain_addrs(o, p)
            length(own) < length(d) && _set_domains!(o, p, _with_first_domains(own, d))
        end
    end
    return d
end
# As LibreOffice saves them: a series after the first without the domains at its end that are the
# first series'.
function _drop_first_domains!(o)
    ps = _tall(o, "chart:series")
    isempty(ps) && return nothing
    first = _domain_addrs(o, ps[1])
    for p in reverse(ps[2:end])                  # from the end: paths before stay good
        own = _domain_addrs(o, p)
        n = length(own)
        while n > 0 && n <= length(first) && own[n] == first[n]
            n -= 1
        end
        n < length(own) && _set_domains!(o, p, own[1:n])
    end
    return nothing
end

"""
    setSeriesRange(c, i; values = nothing, categories = nothing, bubble_sizes = nothing) -> c

Changes the cells series `i` plots. Only those given change, and the series keeps its name and
formatting. References are as for [`addSeries`](@ref): `"B2:B7"` on the chart's sheet, `"Data.B2:B7"`
or `"Data!B2:B7"` on another, or a range object.

`categories` are an XY or bubble series' x values. On other charts they are the chart's, as
LibreOffice keeps them, so every series takes them. `bubble_sizes` is for bubble charts only. A
histogram has only `values`.

```julia
using OpenDocumentSpreadsheets.Charts

ods = openods("budget.ods"; mode = "rw")
c = addChart(ods["Income"], :column; anchor = "F2:M18")
addSeries(c, "B2:B7"; categories = "A2:A7")
setSeriesRange(c, 1; values = "B2:B13", categories = "A2:A13")      # the whole year
```

See [`setSeriesName`](@ref) for its name.
"""
function setSeriesRange(
    c::Chart, i::Integer; values=nothing, categories=nothing, bubble_sizes=nothing
)
    _no_correlation_circle(c, "setSeriesRange")
    all(isnothing, (values, categories, bubble_sizes)) &&
        throw(ODSError("Give `values`, `categories` or `bubble_sizes`."))
    o = _editable(c)
    p = _series_start(o, i)
    class = something(_tget(o, p, "chart:class"), _chart_class(o))
    xy, bubble = class == "chart:scatter", class == "chart:bubble"
    bubble_sizes === nothing ||
        bubble ||
        throw(ODSError("`bubble_sizes` is for bubble charts."))
    sheet = c.sheet
    ref(x) = x === nothing ? nothing : (r=_odf_range(x, sheet); _check_xml_text(r); r)
    vals, cats, sizes = ref(values), ref(categories), ref(bubble_sizes)
    if bubble                                        # values and sizes swapped: the y values are a domain
        if vals !== nothing || cats !== nothing
            d = _keep_shared_domains!(o, i)
            _set_domains!(
                o, p, [something(vals, get(d, 1, "")), something(cats, get(d, 2, ""))]
            )
        end
        sizes === nothing ||
            _set_tag_attrs!(o, p, ["chart:values-cell-range-address" => sizes])
        return c
    end
    if xy && cats !== nothing
        d = _keep_shared_domains!(o, i)
        _set_domains!(o, p, [cats; d[2:end]])
    elseif cats !== nothing                          # the chart's categories, the x axis'
        cp = _tfirst(o, "chart:categories")
        if cp === nothing
            _add_categories!(o, cats)
        else
            _set_tag_attrs!(o, cp, ["table:cell-range-address" => cats])
        end
    end
    if vals !== nothing
        _set_tag_attrs!(o, p, ["chart:values-cell-range-address" => vals])
        class in ("chart:circle", "chart:ring") && _color_new_points!(o, i)
    end
    return c
end
function setSeriesRange(
    c::ChartEx, i::Integer; values=nothing, categories=nothing, bubble_sizes=nothing
)
    categories === nothing || throw(
        ODSError(
            "A histogram takes no `categories`: LibreOffice draws its bins from its values.",
        ),
    )
    bubble_sizes === nothing || throw(ODSError("`bubble_sizes` is for bubble charts."))
    values === nothing && throw(ODSError("Give `values`."))
    o = _editable(c)
    v = _odf_range(values, c.sheet)
    _check_xml_text(v)
    _set_tag_attrs!(o, _series_start(o, i), ["chart:values-cell-range-address" => v])
    return c
end

# A pie's points coloured one by one (as `addSeries` writes them): colours for the points past the
# last coloured one, after its values grew.
function _color_new_points!(o, i::Integer)
    p = _series_start(o, i)
    pts = _tkids(o, p, "chart:data-point")
    isempty(pts) && return nothing
    have = sum(_repeated(_tget(o, q, "chart:repeated")) for q in pts)
    n = _series_length(o, i)
    n > have || return nothing
    new = Any[]
    for k in (have + 1):n
        st = _add_style!(
            o,
            """<style:graphic-properties draw:fill-color="$(_PALETTE[mod1(k, length(_PALETTE))])"/>""",
        )
        push!(new, XML.Element("chart:data-point"; Symbol("chart:style-name") => st))
    end
    p = _series_start(o, i)                          # (styles were added: the path is the same, read again)
    _tinsert!(o, p, last(_tkids(o, p, "chart:data-point"))[end] + 1, new...)
    return nothing
end

#
# Deleting a series
#

"""
    deleteSeries(c, i) -> c

Deletes series `i`. The other series keep their colours, formatting, labels and legend entries, and
those after it move up one place. A chart may be left with no series, for [`addSeries`](@ref) to
fill.

On a combo chart, when no series is left on one of its y axes, the secondary axis goes, and the
series left on it move to the primary one. A stock chart's series are its prices, by their places,
and a histogram has one series: deleting one is an error. To delete the whole chart, use
[`deleteChart`](@ref).

```julia
using OpenDocumentSpreadsheets.Charts

ods = openods("budget.ods"; mode = "rw")
c = addChart(ods["Income"], :column; anchor = "F2:M18")
addSeries(c, "B2:B13"; categories = "A2:A13")
addSeries(c, "B2:B7")
deleteSeries(c, 2)
```
"""
function deleteSeries(c::Chart, i::Integer)
    o = _editable(c)
    p = _series_start(o, i)
    _chart_class(o) == "chart:stock" && throw(
        ODSError(
            "A stock chart's series are its prices, by their places: one can't be deleted. Delete the chart with `deleteChart`.",
        ),
    )
    something(_tget(o, p, "chart:class"), _chart_class(o)) in
    ("chart:scatter", "chart:bubble") && _keep_shared_domains!(o, i)
    secondary = _tget(o, p, "chart:attached-axis") == "secondary-y"
    _tdelete!(o, p)
    _drop_empty_secondary!(o, secondary)
    return c
end
function deleteSeries(c::ChartEx, i::Integer)
    return (
        _cx_series(c, i);
        throw(ODSError("A histogram has one series: delete the chart with `deleteChart`."))
    )
end

# After a series on the secondary y axis (`secondary`), or on the primary, was deleted: when none is
# left on that axis but some are on the other, the chart has one y axis, as Excel and XLSX.jl leave it.
function _drop_empty_secondary!(o, secondary::Bool)
    ax = _tfirst(o, "chart:axis"; pred=n -> _tattr(n, "chart:name") == "secondary-y")
    ax === nothing && return nothing
    onsec(n) = _tattr(n, "chart:attached-axis") == "secondary-y"
    sec = _tall(o, "chart:series"; pred=onsec)
    nprim = _series_count(o) - length(sec)
    if secondary ? (isempty(sec) && nprim > 0) : (nprim == 0 && !isempty(sec))
        for p in sec                                 # (attributes changed in place: the paths hold)
            _set_tag_attrs!(o, p, ["chart:attached-axis" => "primary-y"])
        end
        _tdelete!(o, ax)
    end
    return nothing
end

#
# Moving a chart
#

"""
    setChartAnchor(c, anchor) -> c

Moves or resizes chart `c` on its sheet to cover the cells in `anchor`, a range such as `"D2:K15"`,
as [`addChart`](@ref) places a new chart: anchored in its first cell and resizing with its cells up to
the last. `c.from` and `c.to` give the cells it covers now.

A chart anchored to the page, as a chart sheet's is, is anchored to the cells from then on. A flat
file's (`.fods`) own charts can't be moved here: that is an error.

```julia
using OpenDocumentSpreadsheets.Charts

ods = openods("budget.ods"; mode = "rw")
c = addChart(ods["Income"], :column; anchor = "F2:M18")
addSeries(c, "B2:B13"; categories = "A2:A13")
setChartAnchor(c, "D2:K15")
```
"""
function setChartAnchor(c::AbstractChart, anchor::Union{AbstractString,CellRange})
    xf = c.package
    _require_writable(xf, "move a chart")
    rng = anchor isa CellRange ? anchor : CellRange(String(anchor))
    r, col = row_number(rng.start), column_number(rng.start)
    tr, tc = row_number(rng.stop), column_number(rng.stop)
    f = _frame(c)
    ws = f.ws
    page = _is_page_frame(ws, c.name)
    pk = if ws.pagecharts === nothing
        nothing
    else
        findfirst(img -> img.object == c.name, ws.pagecharts)
    end
    from = _find_frame(c; positions=true).from
    r0, c0 = row_number(CellRef(from)), column_number(CellRef(from))
    width = sum(_col_cm(ws, x) for x in col:tc)
    height = sum(_row_cm(ws, x) for x in r:tr)
    fe0 = ws.frames === nothing ? nothing : get(ws.frames, (r0, c0), nothing)
    k = if page || pk !== nothing || fe0 === nothing
        nothing
    else
        findfirst(img -> img.object == c.name, fe0.added)
    end
    if k !== nothing || pk !== nothing               # a chart added here (a chart sheet's: from the page)
        img = k === nothing ? ws.pagecharts[pk] : fe0.added[k]
        k === nothing ? deleteat!(ws.pagecharts, pk) : deleteat!(fe0.added, k)
        img.torow, img.tocol, img.width, img.height, img.endx, img.endy = tr,
        tc, width, height, _col_cm(ws, tc),
        _row_cm(ws, tr)
        push!(_frame_edit!(ws, r, col).added, img)
    else
        xf.container !== nothing &&
            xf.container.zip === nothing &&
            throw(
                ODSError(
                    "The chart `$(c.name)` is a flat file's (.fods) own, and can't be moved here.",
                ),
            )
        # the file's frame, or one a delete moved: taken from its cell as it is now, and put in the new one
        km = if page || fe0 === nothing
            nothing
        else
            findfirst(m -> _href_object(m.first) == c.name, fe0.moved)
        end
        if km === nothing
            x = if ws.opstart >= length(xf.ops)
                f.xml
            else
                _rewritten(f.xml, xf.ops[(ws.opstart + 1):end])
            end
            if page
                _page_gone!(ws, c.name)
            else
                push!(_frame_edit!(ws, r0, c0).objremoved, c.name)
            end
        else
            x = _moved_now(ws, fe0.moved[km])
            deleteat!(fe0.moved, km)
        end
        end_cell = SheetCore.quoteit(ws.name) * "." * _cellname(tr, tc)
        x = _with_frame_attrs(
            x,
            [
                "table:end-cell-address" => end_cell,
                "table:end-x" => _fmt_cm(_col_cm(ws, tc)),
                "table:end-y" => _fmt_cm(_row_cm(ws, tr)),
                "svg:width" => _fmt_cm(width),
                "svg:height" => _fmt_cm(height),
                "svg:x" => "0cm",
                "svg:y" => "0cm",
            ],
        )
        push!(_frame_edit!(ws, r, col).moved, x => length(xf.ops))
    end
    page || pk !== nothing || _touch_cell!(ws, r0, c0)
    _touch_cell!(ws, r, col)
    # the object's page is the frame's size, as LibreOffice keeps it
    o = _editable(c)
    _tset!(
        o, _chart_el(o), ["svg:width" => _fmt_cm(width), "svg:height" => _fmt_cm(height)]
    )
    return c
end

# A frame's XML with these attributes of its start tag set.
function _with_frame_attrs(x::AbstractString, attrs)
    e = _start_tag_end(x)
    tag = String(SubString(x, 1, e))
    for (k, v) in attrs
        val = sprint(_escape_attr, v)
        rx = Regex("(\\s" * replace(k, ":" => "\\:") * "=)(\"[^\"]*\"|'[^']*')")
        if occursin(rx, tag)
            tag = replace(
                tag, rx => SubstitutionString("\\1\"" * replace(val, "\\" => "\\\\") * "\"")
            )
        else
            i = endswith(tag, "/>") ? lastindex(tag) - 1 : lastindex(tag)
            tag = tag[1:prevind(tag, i)] * " " * k * "=\"" * val * "\"" * tag[i:end]
        end
    end
    return tag * String(SubString(x, nextind(x, e)))
end

#
# Fills
#

"""
    setPlotAreaFill(c, color) -> c
    setChartSpaceFill(c, color) -> c

The fill of the plot area (LibreOffice's chart wall, inside the axes), and of the whole chart, behind
its titles, legend and plot area. `color` is a colour as for [`setSeriesFill`](@ref): hex, a colour
name, a theme colour such as `:accent1`, or a [`SchemeColor`](@ref). `:none` makes it clear, and
`:inherit` removes the setting. Read them back with [`getPlotAreaShapeProps`](@ref) and
[`getChartSpaceShapeProps`](@ref).

```julia
using OpenDocumentSpreadsheets.Charts

ods = openods("budget.ods"; mode = "rw")
c = addChart(ods["Income"], :column; anchor = "F2:M18")
addSeries(c, "B2:B13"; categories = "A2:A13")
setChartSpaceFill(c, "F2F2F2")
setPlotAreaFill(c, :none)
```
"""
function setPlotAreaFill(c::AbstractChart, color)
    o = _editable(c)
    m = _tfirst(o, "chart:wall")
    m === nothing &&
        throw(ODSError("The chart has no plot area of its own to fill (no `chart:wall`)."))
    _style_fill!(o, c.package, _own_style!(o, m), color)
    return c
end
function setChartSpaceFill(c::AbstractChart, color)
    o = _editable(c)
    _style_fill!(o, c.package, _own_style!(o, _chart_el(o)), color)
    return c
end

#
# Where data labels are drawn
#

# XLSX.jl's position names as ODF's (`chart:label-position`), and Excel's names for them.
const _LABEL_ODF = Dict(
    :bestFit => "avoid-overlap",
    :ctr => "center",
    :t => "top",
    :b => "bottom",
    :l => "left",
    :r => "right",
    :inEnd => "inside",
    :outEnd => "outside",
    :inBase => "near-origin",
)
const _LABEL_ALIASES = Dict(
    :center => :ctr,
    :insideEnd => :inEnd,
    :insideBase => :inBase,
    :outsideEnd => :outEnd,
    :above => :t,
    :below => :b,
    :left => :l,
    :right => :r,
)

# The positions LibreOffice keeps for series `i`'s labels: it replaces any other with its default for
# the kind when it reads the file, and draws a pie's and a doughnut's others in their default place.
function _label_positions(o, i::Integer)
    class = something(_tget(o, _series_start(o, i), "chart:class"), _chart_class(o))
    plotattr(k) =
        _style_attr(o, _plot_style(o), k; element="style:chart-properties") == "true"
    stacked = plotattr("chart:stacked") || plotattr("chart:percentage")
    if class in ("chart:bar", "chart:histogram")
        stacked && return (:ctr, :inEnd, :inBase)
        return if plotattr("chart:vertical")
            (:ctr, :l, :r, :inEnd, :outEnd, :inBase)
        else
            (:ctr, :t, :b, :inEnd, :outEnd, :inBase)
        end
    end
    class in ("chart:line", "chart:scatter", "chart:bubble") &&
        return (:ctr, :t, :b, :l, :r)
    class == "chart:area" && return (:ctr, :t)
    class == "chart:circle" &&
        return _chart_class(o) == "chart:ring" ? (:ctr,) : (:bestFit, :ctr, :inEnd, :outEnd)
    class == "chart:ring" && return (:ctr,)
    class == "chart:radar" && return (:ctr, :t, :b, :l, :r, :outEnd)
    class == "chart:filled-radar" && return (:outEnd,)
    return ()
end

"""
    setDataLabelPosition(c, i, position; point = nothing) -> c
    getDataLabelPosition(c, i; point = nothing, pareto = false) -> Union{Nothing,Symbol}

Where the data labels of series `i` are drawn, or only that of point `point` (from 1). LibreOffice
allows only some positions for each kind of chart, and any other is an error:

| Charts | Positions |
|:-------|:----------|
| column, histogram | `:ctr`, `:t`, `:b`, `:inEnd`, `:outEnd`, `:inBase` |
| bar | `:ctr`, `:l`, `:r`, `:inEnd`, `:outEnd`, `:inBase` |
| stacked column and bar | `:ctr`, `:inEnd`, `:inBase` |
| line, XY and bubble | `:ctr`, `:t`, `:b`, `:l`, `:r` |
| area | `:ctr`, `:t` |
| pie | `:bestFit`, `:ctr`, `:inEnd`, `:outEnd` |
| doughnut | `:ctr` |
| radar | `:ctr`, `:t`, `:b`, `:l`, `:r`, `:outEnd` |
| filled radar | `:outEnd` |
| stock | none |

`:ctr` is centred, `:inEnd` and `:outEnd` inside and outside the end of a column or slice, `:inBase`
inside its base, `:t`, `:b`, `:l` and `:r` above, below, left and right, and `:bestFit` LibreOffice's
"best fit". Excel's names are taken too: `:center`, `:insideEnd`, `:insideBase`, `:outsideEnd`,
`:above`, `:below`, `:left` and `:right`. `:inherit` removes the setting, so LibreOffice places them.

Without `point`, every label of the series moves, those placed one by one included, so place
single labels afterwards. This doesn't make labels appear: [`setLabelFlag`](@ref) does.

`getDataLabelPosition` gives the position set (`nothing` when none is), a point's own or else its
series'. `pareto = true` is an error, as LibreOffice has no Pareto charts.

```julia
using OpenDocumentSpreadsheets.Charts

ods = openods("budget.ods"; mode = "rw")
c = addChart(ods["Income"], :column; anchor = "F2:M18")
addSeries(c, "B2:B13"; categories = "A2:A13")
setLabelFlag(c, 1, :value, true)
setDataLabelPosition(c, 1, :inEnd)
setDataLabelPosition(c, 1, :outEnd; point = 3)
getDataLabelPosition(c, 1; point = 3)          # :outEnd
```
"""
function setDataLabelPosition(
    c::AbstractChart, i::Integer, position::Symbol; point::Union{Nothing,Integer}=nothing
)
    o = _editable(c)
    _series_start(o, i)
    point === nothing || point >= 1 || throw(ODSError("Points are numbered from 1."))
    pos = get(_LABEL_ALIASES, position, position)
    if pos !== :inherit
        allowed = _label_positions(o, i)
        kind = getChartKind(c)
        isempty(allowed) && throw(
            ODSError(
                "LibreOffice has no choice of data label positions for a $kind chart."
            ),
        )
        pos in allowed || throw(
            ODSError(
                "`$(repr(position))` is not a data label position LibreOffice keeps for a $kind chart: " *
                "use " *
                join((repr(a) for a in allowed), ", ") *
                ".",
            ),
        )
    end
    key = "chart:label-position"
    set!(st) =
        if pos === :inherit
            _del_style_attrs!(o, st, [key]; element="style:chart-properties")
        else
            _set_style_attrs!(
                o, st, [key => _LABEL_ODF[pos]]; element="style:chart-properties"
            )
        end
    if point !== nothing
        getLabelDeleted(c, i, point) && throw(
            ODSError(
                "Label $point of series $i is deleted, so it has no position to set. " *
                "Show it first with `setLabelDeleted(c, $i, $point, false)`.",
            ),
        )
        pos === :inherit && getSeriesDataPoint(c, i, point) === nothing && return c
        set!(_point_style!(o, i, point))
        return c
    end
    set!(_series_style!(o, i))
    # the points placed one by one take it too
    for q in _tkids(o, _series_start(o, i), "chart:data-point")
        st = _tget(o, q, "chart:style-name")
        st === nothing ||
            _style_attr(o, st, key; element="style:chart-properties") === nothing ||
            set!(st)
    end
    return c
end
function getDataLabelPosition(
    c::AbstractChart, i::Integer; point::Union{Nothing,Integer}=nothing, pareto::Bool=false
)
    _no_pareto(pareto)
    doc = _doc(c)
    s = _series_node(doc, i)
    point === nothing || point >= 1 || throw(ODSError("Points are numbered from 1."))
    pos(n) = (
        v=get(_style(doc, n), "chart:label-position", nothing);
        v === nothing ? nothing : get(_LABEL_POS, v, nothing)
    )
    if point !== nothing
        for (k, q) in _points(doc, s)
            k == point - 1 && (v=pos(q); v === nothing || return v)
        end
    end
    return pos(s)
end

#
# LibreOffice's copy of the data
#

# A value as the table holds it: a number (dates and times as day numbers, true as 1), else NaN.
function _table_number(v, null_date)
    v isa Bool && return Float64(v)
    v isa Real && return Float64(v)
    v isa Dates.DateTime && return SheetCore.datetime_to_serial(v, null_date)
    v isa Dates.Date && return Float64(SheetCore.date_to_serial(v, null_date))
    v isa Dates.Time && return Dates.value(v) / 86_400_000_000_000
    return NaN
end
_table_num_text(x::Float64) = isfinite(x) ? _decimal_text(x) : "NaN"
function _table_float(x::Float64, desc)
    return (
        t=_table_num_text(x);
        "<table:table-cell office:value-type=\"float\" office:value=\"$t\"><text:p>$t</text:p>$desc</table:table-cell>"
    )
end
function _table_string(s, desc)
    return if isempty(s)
        "<table:table-cell office:value-type=\"string\"><text:p/>$desc</table:table-cell>"
    else
        "<table:table-cell office:value-type=\"string\"><text:p>$(_esct(s))</text:p>$desc</table:table-cell>"
    end
end
# The source range, as LibreOffice notes it on a column's first cell: each end with its sheet.
function _table_desc(addr)
    addr === nothing && return ""
    areas = _range_areas(addr)
    ends(s, r, c) = (
        q=SheetCore.quoteit(s) * ".";
        q * _cellname(first(r), first(c)) * ":" * q * _cellname(last(r), last(c))
    )
    t = if isempty(areas) || any(a -> a[1] === nothing, areas)
        String(addr)
    else
        join((ends(a...) for a in areas), " ")
    end
    return "<draw:g><svg:desc>$(_esct(t))</svg:desc></draw:g>"
end
# LibreOffice's name for a range without one: its column, or its row when it runs along one.
function _table_label(addr)
    areas = addr === nothing ? [] : _range_areas(addr)
    (isempty(areas) || areas[1][1] === nothing) && return "Column"
    _, r, c = areas[1]
    return if length(r) == 1 && length(c) > 1
        "Row $(first(r))"
    else
        "Column " * SheetCore.encode_column_number(first(c))
    end
end

# The table's columns, in LibreOffice's order: for each series its x values (unless they are the
# first series'), y values, bubble sizes, then the cells of its error bars (x, then y; plus, then
# minus). Each: (header text, the header's cells, range, values).
function _table_columns(xf::ODSFile, doc::_ChartDoc)
    cols = []
    refs = Dict{String,Any}()
    vals(addr) =
        addr === nothing ? Any[] : get!(() -> _chart_ref(xf, addr).data, refs, addr)
    col!(addr; name=nothing, label=nothing) =
        push!(cols, (something(name, _table_label(addr)), label, addr, vals(addr)))
    firstx = missing
    for a in _series_addrs(doc)
        name, _ = _series_name(xf, a)
        if a.tag in (:scatterChart, :bubbleChart)
            firstx === missing && (firstx = a.categories)
            a.categories === nothing ||
                (a.categories == firstx && !isempty(cols)) ||
                col!(a.categories)
        end
        if a.tag === :bubbleChart
            col!(a.values)
            col!(a.sizes; name, label=a.label)
        else
            col!(a.values; name, label=a.label)
        end
        bars = _children(a.node, "chart:error-indicator")
        for dim in ("x", "y"), e in bars
            something(_get(e, "chart:dimension"), "y") == dim || continue
            d = _style(doc, e)
            for k in ("chart:error-upper-range", "chart:error-lower-range")
                haskey(d, k) && col!(d[k])
            end
        end
    end
    return cols
end

# The `local-table` LibreOffice keeps in a chart, made from the cells now.
function _local_table(c::Chart)
    xf = c.package
    doc = _doc(c)
    cols = _table_columns(xf, doc)
    isempty(cols) && return nothing
    xy = any(a -> a.tag in (:scatterChart, :bubbleChart), _series_addrs(doc))
    cataddr = xy ? nothing : _categories_addr(doc)
    cats = cataddr === nothing ? Any[] : _chart_ref(xf, cataddr).data
    n = max(length(cats), maximum(length(col[4]) for col in cols))
    io = IOBuffer()
    print(
        io,
        "<table:table table:name=\"local-table\"><table:table-header-columns><table:table-column/></table:table-header-columns>",
        "<table:table-columns><table:table-column",
        length(cols) > 1 ? " table:number-columns-repeated=\"$(length(cols))\"" : "",
        "/></table:table-columns><table:table-header-rows><table:table-row><table:table-cell><text:p/></table:table-cell>",
    )
    for (name, label, _, _) in cols
        print(io, _table_string(name, label === nothing ? "" : _table_desc(label)))
    end
    print(io, "</table:table-row></table:table-header-rows><table:table-rows>")
    for r in 1:n
        desc(addr) = r == 1 ? _table_desc(addr) : ""
        print(io, "<table:table-row>")
        if cataddr === nothing
            print(io, _table_string(string(r), ""))
        else
            v = get(cats, r, missing)
            print(
                io,
                if v isa AbstractString
                    _table_string(v, desc(cataddr))
                elseif v === missing || v === nothing
                    _table_string("", desc(cataddr))
                else
                    _table_float(_table_number(v, xf.null_date), desc(cataddr))
                end,
            )
        end
        for (_, _, addr, data) in cols
            print(
                io,
                _table_float(
                    _table_number(get(data, r, missing), xf.null_date), desc(addr)
                ),
            )
        end
        print(io, "</table:table-row>")
    end
    print(io, "</table:table-rows></table:table>")
    return String(take!(io))
end

"""
    refreshChartData(c::Chart) -> Chart
    refreshChartData(ws::Worksheet) -> Int
    refreshChartData(xf::ODSFile) -> Int

Read again the cells a chart plots, and save their present values in the chart.

LibreOffice keeps a copy of a chart's data in the chart (its `local-table`). It draws from the
cells when it opens a spreadsheet, so it doesn't need the copy there, but programs that show a
chart without its cells do, as does LibreOffice for a chart copied out of the spreadsheet. A
chart made here has no copy, and editing cells or series leaves a file's own charts with an old
one. This writes it as LibreOffice does: the categories, then for each series its x values, y
values, bubble sizes and the cells of its error bars, under the series' names. Text and blank
cells are saved as no value, and dates as day numbers. On XY and bubble charts, a later series
whose x values are the first series' is left to share them, as LibreOffice saves it.
[`getChartData`](@ref) reads the cells, not the copy.

Given a worksheet or a file, it does this for every chart there, and returns how many it
refreshed. Histograms, whose bins LibreOffice works out itself, and correlation circles are skipped;
one given alone is an error.

OpenDocumentSpreadsheets can't calculate formulas. A formula's saved result is used, even if it
is out of date, and one with none counts as a blank cell. Call it after the last change to a
chart's cells or series: later changes leave the copy behind again.

```julia
using OpenDocumentSpreadsheets.Charts

ods = openods("budget.ods"; mode = "rw")
c = addChart(ods["Income"], :column; anchor = "F2:M18")
addSeries(c, "B2:B13"; categories = "A2:A13")
refreshChartData(c)                  # or refreshChartData(ods), after the last change
```
"""
function refreshChartData(c::Chart)
    _no_correlation_circle(c, "refreshChartData")
    o = _editable(c)
    xml = _local_table(c)
    root = _tkids(o, Int[])[1]
    for p in ("office", "table", "text", "draw", "svg")
        k = "xmlns:" * p
        _tget(o, root, k) === nothing && _tset!(o, root, [k => _URI_OF_PREFIX[p]])
    end
    _chart_class(o) in ("chart:scatter", "chart:bubble") && _drop_first_domains!(o)
    ch = _chart_el(o)
    _tdelete_kids!(o, ch, n -> XML.tag(n) == "table:table")
    xml === nothing || _tappend!(o, ch, _tfrag(xml)...)
    return c
end
function refreshChartData(::ChartEx)
    return throw(
        ODSError(
            "LibreOffice works out a histogram's bins itself, so its copy of the data can't be refreshed here.",
        ),
    )
end
function refreshChartData(x::Union{Worksheet,ODSFile})
    return count(getCharts(x)) do c
        (c isa Chart && !_is_correlation_circle(_doc(c))) || return false
        refreshChartData(c)
        return true
    end
end
