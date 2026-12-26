# Creating charts: XLSX.jl's `addChart`, `addSeries`, `makeCombo` and
# `deleteChart`, writing LibreOffice's chart objects in LibreOffice's own look. A chart added here is a frame in its first cell (resizing with its cells to the last, as
# pictures are) and an object whose text the workbook keeps (`ODSFile.chartobjs`) until it is saved. A
# chart's object is changed as text: its styles are added before `</office:automatic-styles>`, its
# series before `<chart:wall`, its categories into the x axis.

#
# LibreOffice's look
#

const _PALETTE = [
    "#004586",
    "#ff420e",
    "#ffd320",
    "#579d1c",
    "#7e0021",
    "#83caff",
    "#314004",
    "#aecf00",
    "#4b1f6f",
    "#ff950e",
    "#c5000b",
    "#0084d1",
]
# LibreOffice's automatic symbols, in order
const _AUTO_SYMBOLS = [
    "square",
    "diamond",
    "arrow-down",
    "arrow-up",
    "arrow-right",
    "arrow-left",
    "bow-tie",
    "hourglass",
    "circle",
    "star",
    "x",
    "plus",
    "asterisk",
    "horizontal-bar",
    "vertical-bar",
]
# a new Calc document's theme
const _LO_THEME = Dict(
    "accent1" => "#18a303",
    "accent2" => "#0369a3",
    "accent3" => "#a33e03",
    "accent4" => "#8e03a3",
    "accent5" => "#c99c00",
    "accent6" => "#c9211e",
    "dark1" => "#000000",
    "light1" => "#ffffff",
    "dark2" => "#000000",
    "light2" => "#ffffff",
    "hyperlink" => "#0000ee",
    "followed-hyperlink" => "#551a8b",
)
const _THEME_TOKENS = Dict(
    :accent1 => "accent1",
    :accent2 => "accent2",
    :accent3 => "accent3",
    :accent4 => "accent4",
    :accent5 => "accent5",
    :accent6 => "accent6",
    :tx1 => "dark1",
    :dk1 => "dark1",
    :bg1 => "light1",
    :lt1 => "light1",
    :tx2 => "dark2",
    :dk2 => "dark2",
    :bg2 => "light2",
    :lt2 => "light2",
    :hlink => "hyperlink",
    :folHlink => "followed-hyperlink",
)

const _CHART_ROOT = """<?xml version="1.0" encoding="UTF-8"?>
<office:document-content$(_xmlns(("office", "ooo", "fo", "xlink", "dc", "meta", "style", "text", "draw", "dr3d", "svg", "chart", "table", "number", "of", "loext", "chartooo"))) office:version="VERSION">"""

const _TEXT10 = """<style:text-properties fo:font-size="10pt" style:font-size-asian="10pt" style:font-size-complex="10pt"/>"""
function _text_pt(pt)
    return """<style:text-properties fo:font-size="$(pt)pt" style:font-size-asian="$(pt)pt" style:font-size-complex="$(pt)pt"/>"""
end

# XLSX.jl's kinds: (chart:class, the plot area's chart properties, the series' kind, sub-pie)
const _KINDS = Dict(
    :column => ("chart:bar", "", :bar),
    :bar => ("chart:bar", " chart:vertical=\"true\"", :bar),
    :stackedColumn => ("chart:bar", " chart:stacked=\"true\"", :bar),
    :stackedBar => ("chart:bar", " chart:vertical=\"true\" chart:stacked=\"true\"", :bar),
    :percentStackedColumn => ("chart:bar", " chart:percentage=\"true\"", :bar),
    :percentStackedBar =>
        ("chart:bar", " chart:vertical=\"true\" chart:percentage=\"true\"", :bar),
    :line => ("chart:line", "", :line),
    :lineMarkers => ("chart:line", " chart:symbol-type=\"automatic\"", :line),
    :stackedLine => ("chart:line", " chart:stacked=\"true\"", :line),
    :percentStackedLine => ("chart:line", " chart:percentage=\"true\"", :line),
    :stackedLineMarkers =>
        ("chart:line", " chart:symbol-type=\"automatic\" chart:stacked=\"true\"", :line),
    :percentStackedLineMarkers =>
        ("chart:line", " chart:symbol-type=\"automatic\" chart:percentage=\"true\"", :line),
    :area => ("chart:area", "", :bar),
    :stackedArea => ("chart:area", " chart:stacked=\"true\"", :bar),
    :percentStackedArea => ("chart:area", " chart:percentage=\"true\"", :bar),
    :pie => ("chart:circle", "", :pie),
    :doughnut => ("chart:ring", "", :pie),
    :pieOfPie => ("chart:circle", "", :pie),
    :barOfPie => ("chart:circle", "", :pie),   # LibreOffice's
    :scatter => ("chart:scatter", " chart:symbol-type=\"automatic\"", :scatter),
    :bubble => ("chart:bubble", "", :bubble),
    :radar => ("chart:radar", "", :line),
    :filledRadar => ("chart:filled-radar", "", :bar),
    :combo => ("chart:bar", "", :bar),
    # LibreOffice's stock charts: low-high-close, open-low-high-close, and both with volume
    :stock => ("chart:stock", "", :stock),
    :stockOHLC => ("chart:stock", " chart:japanese-candle-stick=\"true\"", :stock),
    :stockVolume => ("chart:stock", "", :stock),
    :stockVolumeOHLC => ("chart:stock", " chart:japanese-candle-stick=\"true\"", :stock),
)

# LibreOffice's line interpolations
const _INTERPOLATIONS = Dict(
    :straight => nothing,
    :smooth => "cubic-spline",
    :bspline => "b-spline",
    :stepStart => "step-start",
    :stepEnd => "step-end",
    :stepCenterX => "step-center-x",
    :stepCenterY => "step-center-y",
)
const _EMPTY_CELLS = Dict(:gap => "leave-gap", :zero => "use-zero", :span => "ignore")

const C_KINDS = Tuple(
    k for k in (
        :column,
        :bar,
        :stackedColumn,
        :stackedBar,
        :percentStackedColumn,
        :percentStackedBar,
        :line,
        :lineMarkers,
        :stackedLine,
        :percentStackedLine,
        :stackedLineMarkers,
        :percentStackedLineMarkers,
        :area,
        :stackedArea,
        :percentStackedArea,
        :pie,
        :doughnut,
        :scatter,
        :bubble,
        :radar,
        :filledRadar,
        :combo,
    )
)

# Every user text a chart gets is escaped here as the setter runs, so the XML check is made
# here too, and fails the call that gave it.
_esc(s) = (t=String(s); _check_xml_text(t); sprint(_escape_attr, t))
_esct(s) = (t=String(s); _check_xml_text(t); sprint(_escape_text, t))

# A title's paragraphs: a string (a line break starts a new paragraph, as XLSX.jl's do), or rich text.
function _title_paras(t)
    t isa AbstractString &&
        return join(("<text:p>" * _esct(l) * "</text:p>" for l in split(t, '\n')), "")
    return throw(ODSError("A title is text: a string."))
end

function _check_title(t, what::String)
    return t === nothing ||
           t === false ||
           t isa AbstractString ||
           throw(
               ODSError("LibreOffice's $what can't follow a cell: give the text instead.")
           )
end

# A new chart's object: LibreOffice's chart of `kind`, with its titles and legend, and no series.
function _new_chart_text(
    kind::Symbol; title, subtitle, xtitle, ytitle, threeD::Bool, deep::Bool, version::String
)
    class, plotprops, _ = _KINDS[kind]
    pie = class in ("chart:circle", "chart:ring")
    io = IOBuffer()
    print(
        io,
        replace(_CHART_ROOT, "VERSION" => version),
        "<office:automatic-styles>",
        """<number:number-style style:name="N0"><number:number number:min-integer-digits="1"/></number:number-style>""",
        """<style:style style:name="ch1" style:family="chart"><style:graphic-properties draw:stroke="none"/></style:style>""",
        """<style:style style:name="ch2" style:family="chart"><style:chart-properties chart:auto-position="true"/>""",
        _text_pt(13),
        "</style:style>",
        """<style:style style:name="ch3" style:family="chart"><style:chart-properties chart:auto-position="true"/>""",
        _text_pt(11),
        "</style:style>",
        """<style:style style:name="ch4" style:family="chart"><style:chart-properties chart:auto-position="true"/>""",
        _TEXT10,
        "</style:style>",
        """<style:style style:name="ch5" style:family="chart"><style:chart-properties""",
        plotprops,
        threeD ? " chart:three-dimensional=\"true\"" : "",
        deep ? " chart:deep=\"true\"" : "",
        """ chart:auto-position="true" chart:auto-size="true"/></style:style>""",
    )
    for k in ("ch6", "ch7")
        print(
            io,
            """<style:style style:name="$k" style:family="chart" style:data-style-name="N0"><style:chart-properties chart:display-label="true" chart:logarithmic="false" chart:reverse-direction="false" text:line-break="false" chart:link-data-style-to-source="true" chart:axis-position="0"/><style:graphic-properties svg:stroke-color="#b3b3b3"/>""",
            _TEXT10,
            "</style:style>",
        )
    end
    print(
        io,
        """<style:style style:name="ch8" style:family="chart"><style:graphic-properties svg:stroke-color="#b3b3b3"/></style:style>""",
        """<style:style style:name="ch9" style:family="chart"><style:graphic-properties draw:fill="solid" draw:fill-color="#d9d9d9"/></style:style>""",
        """<style:style style:name="ch10" style:family="chart"><style:graphic-properties draw:fill-color="#d9d9d9"/></style:style>""",
        """<style:style style:name="ch11" style:family="chart"><style:chart-properties chart:auto-position="true"/>""",
        _text_pt(11),
        "</style:style>",
        """<style:style style:name="ch12" style:family="chart"><style:chart-properties chart:auto-position="true" style:rotation-angle="90"/>""",
        _text_pt(11),
        "</style:style>",
        pie ? _PIE_X_STYLE("ch13") : "",
        "</office:automatic-styles><office:body><office:chart>",
        """<chart:chart svg:width="16cm" svg:height="9cm" xlink:href=".." xlink:type="simple" chart:class="$class\"""",
        if kind === :pieOfPie
            " loext:sub-pie=\"true\" loext:split-position=\"2\""
        elseif kind === :barOfPie
            " loext:sub-bar=\"true\" loext:split-position=\"2\""
        else
            ""
        end,
        """ chart:style-name="ch1">""",
    )
    title isa AbstractString && print(
        io,
        """<chart:title chart:style-name="ch2">""",
        _title_paras(title),
        "</chart:title>",
    )
    subtitle === nothing || print(
        io,
        """<chart:subtitle chart:style-name="ch3">""",
        _title_paras(subtitle),
        "</chart:subtitle>",
    )
    print(
        io,
        """<chart:legend chart:legend-position="end" style:legend-expansion="high" chart:style-name="ch4"/>""",
        """<chart:plot-area chart:style-name="ch5">""",
    )
    if !pie
        print(
            io,
            """<chart:axis chart:dimension="x" chart:name="primary-x" chart:style-name="ch6">""",
        )
        xtitle === nothing || print(
            io,
            """<chart:title chart:style-name="ch11">""",
            _title_paras(xtitle),
            "</chart:title>",
        )
        print(
            io,
            "</chart:axis>",
            """<chart:axis chart:dimension="y" chart:name="primary-y" chart:style-name="ch7">""",
        )
        ytitle === nothing || print(
            io,
            """<chart:title chart:style-name="ch12">""",
            _title_paras(ytitle),
            "</chart:title>",
        )
        print(
            io, """<chart:grid chart:style-name="ch8" chart:class="major"/></chart:axis>"""
        )
        threeD && print(
            io,
            """<chart:axis chart:dimension="z" chart:name="primary-z" chart:style-name="ch6"/>""",
        )
    else
        # LibreOffice's pie: axes it doesn't draw, the x axis holding the categories, reversed (clockwise)
        print(
            io,
            """<chart:axis chart:dimension="x" chart:name="primary-x" chart:style-name="ch13"/>""",
            """<chart:axis chart:dimension="y" chart:name="primary-y" chart:style-name="ch7"><chart:grid chart:style-name="ch8" chart:class="major"/></chart:axis>""",
        )
    end
    print(
        io,
        """<chart:wall chart:style-name="ch9"/><chart:floor chart:style-name="ch10"/></chart:plot-area>""",
        "</chart:chart></office:chart></office:body></office:document-content>",
    )
    return String(take!(io))
end

#
# Editing an object's text
#

# The object's text and model entry, made an entry when it is a file's chart (its text now).
function _editable(c::AbstractChart)
    xf = c.package
    _require_writable(xf, "change a chart")
    f = _frame(c)
    if !haskey(xf.chartobjs, c.name)
        if xf.container !== nothing && xf.container.zip === nothing
            # a flat file's own chart: its inline object, which the save replaces
            t = _object_text(f)
            xf.chartobjs[c.name] = ChartObj(t, length(xf.ops), "", t, length(xf.ops))
            return xf.chartobjs[c.name]
        end
        # its styles.xml (line dashes) kept with it, for copies and new dashes
        sp = xf.container === nothing ? "" : _object_source(xf, c.name) * "/styles.xml"
        styles = if !isempty(sp) && sp in partnames(xf.container)
            read_part_text(xf.container, sp)
        else
            ""
        end
        xf.chartobjs[c.name] = ChartObj(_object_text(f), length(xf.ops), styles)
    end
    o = xf.chartobjs[c.name]
    o.nops < length(xf.ops) && (o.text=_chart_text_now(xf, c.name); o.nops=length(xf.ops))
    return o
end

# The next free automatic style name, `ch1`, `ch2`, … (of the object's tree, or of a text).
function _next_style_name(o::ChartObj)
    k = 0
    for c in XML.children(_tnode(o, _auto_styles(o)))          # the styles' names (`chN`) are there
        _isel(c) || continue
        n = _tattr(c, "style:name")
        if n !== nothing && startswith(n, "ch")
            v = tryparse(Int, SubString(n, 3))
            v === nothing || (k = max(k, v))
        end
    end
    return "ch$(k + 1)"
end

# A new automatic style (its property elements' XML), returning its name.
function _add_style!(o, props::AbstractString; datastyle::Bool=false)
    name = _next_style_name(o)
    st =
        "<style:style style:name=\"$name\" style:family=\"chart\"" *
        (datastyle ? " style:data-style-name=\"N0\"" : "") *
        ">" *
        props *
        "</style:style>"
    _tappend!(o, _auto_styles(o), _tfrag1(st))
    return name
end

# Inserts XML before the first element named by `before` (`"<chart:plot-area"`).
function _insert_before!(o, before::AbstractString, xml::AbstractString)
    p = _tfirst(o, strip(lstrip(before, '<')))
    p === nothing && throw(ODSError("The chart's object has no `$before`."))
    return _tinsert!(o, p[1:(end - 1)], p[end], _tfrag(xml)...)
end

# Sets attributes on an automatic style's `style:chart-properties` (or `element`; made, first, if absent).
function _set_style_attrs!(
    o,
    style::AbstractString,
    attrs::Vector{Pair{String,String}};
    element="style:chart-properties",
)
    q = _style_el(o, style)
    q === nothing && throw(ODSError("The chart has no style `$style`."))
    e = _style_prop(o, style, element)
    return if e === nothing
        foreach(p -> _check_xml_text(p.second), attrs)
        _tinsert!(o, q, 1, XML.Element(element; (Symbol(k) => v for (k, v) in attrs)...))
    else
        _tset!(o, e, attrs)
    end
end

_plot_style(o) = _tget(o, _tfirst(o, "chart:plot-area"), "chart:style-name")

#
# Addresses
#

# A reference as XLSX.jl takes it (`"Data!B2:B5"`, `"'My Data'!\$B\$2:\$B\$3"`, `"Data.B2:B5"`, `"B2:B5"` on the
# chart's sheet, a range object) as an ODF range list (`Data.B2:Data.B5`).
function _odf_range(x, sheet::AbstractString)
    s = x isa AbstractString ? String(x) : string(x)
    s = replace(s, '$' => "")
    k = findlast('!', s)
    k === nothing || (s = s[1:prevind(s, k)] * "." * s[nextind(s, k):end])
    areas = _range_areas(
        occursin('.', s) && !startswith(s, '.') ? s : SheetCore.quoteit(sheet) * "." * s
    )
    (isempty(areas) || any(a -> a[1] === nothing, areas)) &&
        throw(ODSError("`$x` is not a reference to cells."))
    out = String[]
    for (sh, r, c) in areas
        q = SheetCore.quoteit(sh)
        push!(
            out,
            q *
            "." *
            _cellname(first(r), first(c)) *
            ":" *
            q *
            "." *
            _cellname(last(r), last(c)),
        )
    end
    return join(out, " ")
end
function _points_of(addr::AbstractString)
    return sum(length(r) * length(c) for (_, r, c) in _range_areas(addr))
end

#
# The API
#

"""
    addChart(ws::Worksheet, kind::Symbol; anchor, title = nothing, xtitle = nothing, ytitle = nothing,
             subtitle = nothing, threeD = false, deep = false) -> Chart (a ChartEx for :histogram)

A new chart of `kind` over the cells of `anchor` (`"F2:M18"`), with no series yet (add them with
[`addSeries`](@ref)): a frame in the first cell, resizing with its cells up to the last, and an object in
LibreOffice's default look.

`kind = :histogram` makes LibreOffice's histogram, which counts the values of its one series in bins:
it returns a [`ChartEx`](@ref), and takes only `anchor`, `title`, `subtitle`, `xtitle` and `ytitle`.
See [`addSeries`](@ref addSeries(::ChartEx, ::Any)) and `setSeriesBinning`.

`kind` is one of `:column`, `:bar`, `:stackedColumn`, `:stackedBar`, `:percentStackedColumn`,
`:percentStackedBar`, `:line`, `:lineMarkers`, `:stackedLine`, `:percentStackedLine`,
`:stackedLineMarkers`, `:percentStackedLineMarkers`, `:area`, `:stackedArea`, `:percentStackedArea`,
`:pie`, `:doughnut`, `:scatter`, `:bubble`, `:radar`, `:filledRadar`, `:combo` (LibreOffice's column and
line chart), `:pieOfPie`, `:barOfPie`, and the stock charts `:stock` (low,
high, close), `:stockOHLC` (open, low, high, close, as candlesticks), `:stockVolume` and
`:stockVolumeOHLC` (a volume series first, in columns on the left axis). A stock chart's series are
added in that order.

`title` is text (`nothing` or `false`: none; LibreOffice has no automatic title). `xtitle` and `ytitle`
title the axes (not on a pie or doughnut). LibreOffice's titles can't follow a cell: a `CellRef` is an
error.

More options:
- `subtitle`; `threeD` and `deep` for a 3-D chart; `dataTable = true` for a data table under the plot;
- `interpolation` of line, XY and radar lines: `:straight`, `:smooth`, `:bspline`, `:stepStart`,
  `:stepEnd`, `:stepCenterX`, `:stepCenterY`;
- `emptyCells`: `:gap`, `:zero` or `:span` (joined over); `includeHidden`: whether hidden cells are
  drawn; `sortByX`: an XY chart's points sorted by x;
- `startAngle` of a pie or doughnut: degrees anticlockwise from three o'clock (LibreOffice's; 90 starts
  at twelve);
- `data`, LibreOffice's chart wizard: a range whose series are made at once, in columns or rows
  (`seriesIn = :columns` or `:rows`), the first row and column holding names and categories
  (`firstRowLabels`, `firstColumnLabels`, both `true` by default).

```julia
using OpenDocumentSpreadsheets.Charts

ods = openods("budget.ods"; mode = "rw")
sh = ods["Costs"]
c = addChart(sh, :column; anchor = "E2:L18", title = "Costs by month", ytitle = "Amount")
addSeries(c, "B2:B13"; categories = "A2:A13", name_ref = "B1")

addChart(ods["Income"], :line; anchor = "E2:L18", data = "A1:B13")  # its series from a range
saveods(ods)
```
"""
function addChart(
    ws::Worksheet,
    kind::Symbol;
    anchor::Union{AbstractString,CellRange},
    title=nothing,
    xtitle=nothing,
    ytitle=nothing,
    subtitle=nothing,
    threeD::Bool=false,
    deep::Bool=false,
    dataTable::Bool=false,
    interpolation::Symbol=:straight,
    emptyCells=nothing,
    includeHidden=nothing,
    sortByX=nothing,
    startAngle=nothing,
    data=nothing,
    seriesIn::Symbol=:columns,
    firstRowLabels::Bool=true,
    firstColumnLabels::Bool=true,
)
    if kind === :histogram      # a column chart, made LibreOffice's histogram
        given = (
            threeD,
            deep,
            dataTable,
            interpolation !== :straight,
            emptyCells !== nothing,
            includeHidden !== nothing,
            sortByX !== nothing,
            startAngle !== nothing,
            data !== nothing,
        )
        names = (
            :threeD,
            :deep,
            :dataTable,
            :interpolation,
            :emptyCells,
            :includeHidden,
            :sortByX,
            :startAngle,
            :data,
        )
        for (g, k) in zip(given, names)
            g && throw(
                ODSError(
                    "A histogram takes `anchor`, `title`, `subtitle`, `xtitle` and `ytitle`; `$k` is for other charts." *
                    (k === :data ? " Add its series with `addSeries`." : ""),
                ),
            )
        end
        return _make_histogram!(
            addChart(ws, :column; anchor, title, subtitle, xtitle, ytitle)
        )
    end
    _check_chart_options(
        kind;
        title,
        xtitle,
        ytitle,
        subtitle,
        threeD,
        deep,
        dataTable,
        interpolation,
        emptyCells,
        includeHidden,
        sortByX,
        startAngle,
        data,
        seriesIn,
    )
    xf = get_odsfile(ws)
    _require_writable(xf, "add a chart")
    title, subtitle, xtitle, ytitle = _rich(title),
    _rich(subtitle), _rich(xtitle),
    _rich(ytitle)
    rng = anchor isa CellRange ? anchor : CellRange(String(anchor))
    r, c = row_number(rng.start), column_number(rng.start)
    tr, tc = row_number(rng.stop), column_number(rng.stop)
    version = something(xf.version, "1.4")
    name = _new_object_name(xf)
    text = _new_chart_text(
        kind;
        title=title === false ? nothing : title,
        subtitle,
        xtitle,
        ytitle,
        threeD,
        deep,
        version=version in ("1.3", "1.4") ? version : "1.4",
    )
    width = sum(_col_cm(ws, x) for x in c:tc)
    height = sum(_row_cm(ws, x) for x in r:tr)
    # the object's page is the frame's size, as LibreOffice's (its custom positions are on it)
    text = replace(
        text,
        "svg:width=\"16cm\" svg:height=\"9cm\"" => "svg:width=\"$(_fmt_cm(width))\" svg:height=\"$(_fmt_cm(height))\"";
        count=1,
    )
    xf.chartobjs[name] = o = ChartObj(text, length(xf.ops))
    kind === :combo && _secondary_y!(o)
    _plot_options!(o; interpolation, emptyCells, includeHidden, sortByX, startAngle)
    dataTable && _insert_before!(o, "<chart:plot-area", "<loext:data-table/>")
    _KINDS[kind][1] == "chart:stock" &&
        _stock_parts!(o, kind in (:stockVolume, :stockVolumeOHLC))
    img = ImageData(
        "", "", tr, tc, width, height, _col_cm(ws, tc), _row_cm(ws, tr), "", "", name
    )
    push!(_frame_edit!(ws, r, c).added, img)
    _touch_cell!(ws, r, c)
    ch = Chart(
        xf,
        name * "/content.xml",
        name,
        nothing,
        ws.name,
        _cellname(r, c),
        _cellname(tr, tc),
    )
    _rich_titles!(o, title, subtitle, xtitle, ytitle)
    data === nothing ||
        _add_data_series!(ch, o, data, seriesIn, firstRowLabels, firstColumnLabels)
    return ch
end

# Checks `addChart`'s options for a chart of `kind`, before anything is made.
function _check_chart_options(
    kind::Symbol;
    title,
    xtitle,
    ytitle,
    subtitle,
    threeD,
    deep,
    dataTable,
    interpolation,
    emptyCells,
    includeHidden,
    sortByX,
    startAngle,
    data,
    seriesIn,
)
    haskey(_KINDS, kind) || throw(
        ODSError(
            "Unknown chart kind `:$kind`. The kinds are $(join(string.(":", sort!([collect(keys(_KINDS)); :histogram])), ", ")).",
        ),
    )
    class = _KINDS[kind][1]
    pie = class in ("chart:circle", "chart:ring")
    haskey(_INTERPOLATIONS, interpolation) || throw(
        ODSError(
            "Unknown interpolation `:$interpolation`: use $(join(string.(":", sort!(collect(keys(_INTERPOLATIONS)))), ", ")).",
        ),
    )
    interpolation === :straight ||
        class in ("chart:line", "chart:scatter", "chart:radar") ||
        throw(ODSError("`interpolation` is for line, XY and radar charts."))
    emptyCells === nothing ||
        haskey(_EMPTY_CELLS, emptyCells) ||
        throw(ODSError("`emptyCells` is :gap, :zero or :span."))
    includeHidden === nothing ||
        includeHidden isa Bool ||
        throw(ODSError("`includeHidden` is true or false."))
    sortByX === nothing ||
        (sortByX isa Bool && class == "chart:scatter") ||
        throw(ODSError("`sortByX` (true or false) is for XY charts."))
    startAngle === nothing ||
        (startAngle isa Integer && 0 <= startAngle < 360 && pie) ||
        throw(ODSError("`startAngle` (0 to 359 degrees) is for pie and doughnut charts."))
    dataTable && pie && throw(ODSError("A pie or doughnut has no data table."))
    seriesIn in (:columns, :rows) || throw(ODSError("`seriesIn` is :columns or :rows."))
    data !== nothing &&
        class == "chart:bubble" &&
        throw(
            ODSError("A bubble chart's series need their sizes: add them with `addSeries`.")
        )
    threeD &&
        class == "chart:stock" &&
        throw(ODSError("LibreOffice has no 3-D stock chart."))
    title === true && throw(ODSError("`title = true` has no text: give the title's text."))
    _check_title(title, "titles")
    _check_title(xtitle, "axis titles")
    _check_title(ytitle, "axis titles")
    _check_title(subtitle, "subtitles")
    pie &&
        (xtitle !== nothing || ytitle !== nothing) &&
        throw(ODSError("A $(kind) chart has no axes to title."))
    deep && !threeD && throw(ODSError("`deep` is for a 3-D chart: add `threeD = true`."))
    return nothing
end

# LibreOffice's own options, on the plot area's style.
function _plot_options!(o; interpolation, emptyCells, includeHidden, sortByX, startAngle)
    opts = Pair{String,String}[]
    interpolation === :straight ||
        push!(opts, "chart:interpolation" => _INTERPOLATIONS[interpolation])
    emptyCells === nothing ||
        push!(opts, "chart:treat-empty-cells" => _EMPTY_CELLS[emptyCells])
    includeHidden === nothing ||
        push!(opts, "chart:include-hidden-cells" => string(includeHidden))
    sortByX === nothing || push!(opts, "chart:sort-by-x-values" => string(sortByX))
    startAngle === nothing || push!(opts, "chart:angle-offset" => string(startAngle))
    isempty(opts) || _set_style_attrs!(o, _plot_style(o), opts)
    return nothing
end

# The runs of a new chart's rich titles, in place of the plain text written with the object.
function _rich_titles!(o, title, subtitle, xtitle, ytitle)
    for (t, st) in ((title, "ch2"), (subtitle, "ch3"), (xtitle, "ch11"), (ytitle, "ch12"))
        t isa RichTextString || continue
        p = _tfirst(o, "chart:title"; pred=n -> _tattr(n, "chart:style-name") == st)
        p === nothing && (
            p = _tfirst(o, "chart:subtitle"; pred=n -> _tattr(n, "chart:style-name") == st)
        )
        p === nothing && continue
        paras = _tfrag(_rich_title_paras(o, t))            # its text styles go in the automatic styles
        n = _tnode(o, p)
        _treplace!(o, p, _telement(n, _tpairs(n), paras))
    end
    return nothing
end

# A stock chart's own parts, as LibreOffice's: with volume, a secondary y axis
# for the prices; the gain and loss markers and the range line.
function _stock_parts!(o, volume::Bool)
    volume && _secondary_y!(o)
    gain = _add_style!(o, """<style:graphic-properties draw:fill-color="#ffffff"/>""")
    loss = _add_style!(
        o,
        """<style:graphic-properties svg:stroke-color="#b3b3b3" draw:fill-color="#000000"/>""",
    )
    range = _add_style!(
        o,
        """<style:graphic-properties svg:stroke-color="$(volume ? "#ff420e" : "#004586")"/>""",
    )
    return _insert_before!(
        o,
        "<chart:wall",
        "<chart:stock-gain-marker chart:style-name=\"$gain\"/><chart:stock-loss-marker chart:style-name=\"$loss\"/>" *
        "<chart:stock-range-line chart:style-name=\"$range\"/>",
    )
end

# LibreOffice's chart wizard: the series of a range, in its columns or rows, the first row and
# column holding the names and the categories (XY: the x values).
function _add_data_series!(
    c::Chart, o, data, seriesIn::Symbol, firstRow::Bool, firstCol::Bool
)
    areas = _range_areas(_odf_range(data, c.sheet))
    length(areas) == 1 || throw(ODSError("`data` is one range of cells."))
    sh, rows, cols = only(areas)
    q = SheetCore.quoteit(sh)
    ref(r1, c1, r2, c2) = q * "." * _cellname(r1, c1) * ":" * q * "." * _cellname(r2, c2)
    r0, c0 = first(rows), first(cols)
    r1, c1 = r0 + firstRow, c0 + firstCol
    (r1 > last(rows) || c1 > last(cols)) &&
        throw(ODSError("`data` holds no values beside its labels."))
    if seriesIn === :columns
        cats = firstCol ? ref(r1, c0, last(rows), c0) : nothing
        for j in c1:last(cols)
            addSeries(
                c,
                ref(r1, j, last(rows), j);
                categories=cats,
                name_ref=firstRow ? ref(r0, j, r0, j) : nothing,
            )
        end
    else
        cats = firstRow ? ref(r0, c1, r0, last(cols)) : nothing
        for i in r1:last(rows)
            addSeries(
                c,
                ref(i, c1, i, last(cols));
                categories=cats,
                name_ref=firstCol ? ref(i, c0, i, c0) : nothing,
            )
        end
    end
    # the range and its layout, as the wizard writes them on the plot area
    labels = if firstRow && firstCol
        "both"
    elseif firstRow
        "row"
    elseif firstCol
        "column"
    else
        "none"
    end
    _tset!(
        o,
        _tfirst(o, "chart:plot-area"),
        [
            "table:cell-range-address" => ref(r0, c0, last(rows), last(cols)),
            "chart:data-source-has-labels" => labels,
        ],
    )
    seriesIn === :rows &&
        _set_style_attrs!(o, _plot_style(o), ["chart:series-source" => "rows"])
    return c
end

# A secondary y axis, at the plot's right (a combo chart's line group; a stock chart's prices),
# in a style of its own: the primary axis' crosses at 0, which would draw it over the primary. ODF's
# order is axes, then series: LibreOffice ignores an axis after the series.
function _secondary_y!(o)
    ax = _add_style!(
        o,
        """<style:chart-properties chart:display-label="true" chart:logarithmic="false" chart:reverse-direction="false" text:line-break="false" chart:link-data-style-to-source="true" chart:axis-position="end"/><style:graphic-properties svg:stroke-color="#b3b3b3"/>""" *
        _TEXT10;
        datastyle=true,
    )
    return _insert_before!(
        o,
        _has_series(o) ? "<chart:series" : "<chart:wall",
        "<chart:axis chart:dimension=\"y\" chart:name=\"secondary-y\" chart:style-name=\"$ax\"/>",
    )
end

# The class of the chart and whether it is an XY, bubble, pie, line-like or combo chart.
_chart_class(o) = _tget(o, _chart_el(o), "chart:class")
# A column and line chart: a bar chart with a secondary y axis or line series.
# (the line series were looked for with a regex holding a backspace character: never found)
function _is_combo(o)
    return _chart_class(o) == "chart:bar" && (
        _has_secondary_y(o) ||
        _tfirst(o, "chart:series"; pred=n -> _tattr(n, "chart:class") == "chart:line") !==
        nothing
    )
end
_has_series(o) = _tfirst(o, "chart:series") !== nothing
_series_count(o) = length(_tall(o, "chart:series"))
function _has_secondary_y(o)
    return _tfirst(o, "chart:axis"; pred=n -> _tattr(n, "chart:name") == "secondary-y") !==
           nothing
end

const _MARKERS = Dict(
    :circle => "circle",
    :square => "square",
    :diamond => "diamond",
    :triangle => "arrow-up",
    :x => "x",
    :plus => "plus",
    :star => "asterisk",
    :dash => "horizontal-bar",
    :dot => "arrow-right",
    # LibreOffice's own
    :arrowDown => "arrow-down",
    :arrowLeft => "arrow-left",
    :arrowUp => "arrow-up",
    :arrowRight => "arrow-right",
    :bowTie => "bow-tie",
    :hourglass => "hourglass",
    :loStar => "star",
    :asterisk => "asterisk",
    :hBar => "horizontal-bar",
    :vBar => "vertical-bar",
)

# A colour given as XLSX.jl takes it: hex, a Colors.jl name, a theme token (`"accent1"`, `:tx1`) or a
# SchemeColor — the document's theme colour, resolved: LibreOffice keeps no theme reference in a chart.
function _color_spec(xf, c)
    c === nothing && return nothing
    c isa SchemeColor && return (_color_value(xf, c)[1], nothing)
    tok = c isa Symbol ? c : Symbol(c)
    if haskey(_THEME_TOKENS, tok)
        slot = _THEME_TOKENS[tok]
        return (_theme_colors(xf)[slot], slot)
    end
    c isa Symbol && throw(
        ODSError(
            "`:$c` is not a colour: give a hex value (\"FF0000\"), a colour name or a theme colour (:accent1).",
        ),
    )
    return (
        try
            SheetCore.odf_color(String(c))
        catch e
            e isa ODSError || rethrow()
            throw(
                ODSError(
                    "`$c` is not a colour: give a hex value (\"FF0000\"), a colour name or a theme colour (:accent1).",
                ),
            )
        end,
        nothing,
    )
end

# The document's theme colours (styles.xml's `loext:theme`), else LibreOffice's for a new document.
function _theme_colors(xf)
    d = copy(_LO_THEME)
    xf.container === nothing && return d
    s = try
        (
            if xf.container.zip === nothing
                xf.content
            else
                read_part_text(xf.container, "styles.xml")
            end
        )
    catch e
        _content_error(e) || rethrow()
        ""
    end
    for m in
        eachmatch(r"<loext:color loext:name=\"([^\"]*)\" loext:color=\"([^\"]*)\"/>", s)
        d[m.captures[1]] = m.captures[2]
    end
    return d
end

"""
    addSeries(c::Chart, values; categories = nothing, name = nothing, name_ref = nothing, bubble_sizes = nothing,
              markers = nothing, smooth = nothing, line = nothing, color = nothing, group = nothing) -> Chart

Adds a series to a chart, in LibreOffice's form:
- `values` (and `categories`, `name_ref`, `bubble_sizes`) are references: `"Data.B2:B7"`, `"Data!B2:B7"`,
  `"B2:B7"` (on the chart's sheet), or a range object.
- `categories` are the x axis's (a chart's, not a series': a different range later is an error),
  or an XY or bubble series' x values. `bubble_sizes` is required on a bubble chart.
- `name` is the series' name as text (`loext:label-string`), `name_ref` a cell holding it.
- `markers` (`true`, `false` or a symbol: `:circle`, `:square`, `:diamond`, `:triangle`, `:x`, `:plus`,
  `:star`, `:dash`, `:dot`, `:none`, `:auto`, and LibreOffice's `:arrowDown`, `:arrowLeft`, `:bowTie`,
  `:hourglass`, `:loStar`, `:vBar`) on line, radar and XY series; `:picture` is an error (no picture).
- `smooth` on line and XY series: LibreOffice smooths a chart's lines all or none, so a series that
  differs from those before is an error.
- `line` joins an XY series' points.
- `color` (hex, a colour name, or a theme colour such as `:accent1`) is the series' colour (not on a pie
  or doughnut, whose points are coloured one by one).
- `group` (`:column` or `:line`) is required on a `:combo` chart and refused elsewhere.

```julia
using OpenDocumentSpreadsheets.Charts

ods = openods("budget.ods"; mode = "rw")
sh = ods["Income"]
sh["D1"] = "Target"
for r in 2:13; sh[r, 4] = 1100.0; end
c = addChart(sh, :lineMarkers; anchor = "F2:M18")
addSeries(c, "B2:B13"; categories = "A2:A13", name_ref = "B1", color = "1F4E79")
addSeries(c, "D2:D13"; name = "Target", markers = false)
saveods(ods)
```
"""
function addSeries(
    c::Chart,
    values;
    categories=nothing,
    name=nothing,
    name_ref=nothing,
    bubble_sizes=nothing,
    markers=nothing,
    smooth=nothing,
    line=nothing,
    color=nothing,
    group=nothing,
)
    _no_correlation_circle(c, "addSeries")
    o = _editable(c)
    class = _chart_class(o)
    combo = _is_combo(o)
    pie = class in ("chart:circle", "chart:ring")
    xy = class == "chart:scatter"
    bubble = class == "chart:bubble"
    isline = xy || class in ("chart:line", "chart:radar") || (combo && group === :line)
    _check_series_options(
        o;
        categories,
        name,
        name_ref,
        bubble_sizes,
        markers,
        smooth,
        line,
        color,
        group,
        isline,
    )
    sheet = c.sheet
    vals = _odf_range(values, sheet)
    cats = categories === nothing ? nothing : _odf_range(categories, sheet)
    cats === nothing || xy || bubble || _chart_categories!(o, cats)
    class == "chart:stock" && return _add_stock_series!(c, o, vals, name, name_ref, color)
    smooth === nothing || _chart_smoothing!(o, smooth)
    st = _new_series_style!(
        c,
        o,
        color,
        isline ? _series_symbol(o, markers) : nothing,
        isline && (!xy || line === true),
        xy,
    )
    io = IOBuffer()
    serclass = if combo
        (group === :line ? "chart:line" : "chart:bar")
    elseif class == "chart:ring"
        "chart:circle"
    else
        class
    end
    print(
        io,
        "<chart:series chart:style-name=\"$st\" chart:values-cell-range-address=\"",
        _esc(bubble ? _odf_range(bubble_sizes, sheet) : vals),
        "\"",
    )
    name_ref === nothing ||
        print(io, " chart:label-cell-address=\"", _esc(_odf_range(name_ref, sheet)), "\"")
    name === nothing || print(
        io,
        " loext:label-string=\"",
        _esc("\"" * replace(String(name), "\"" => "\"\"") * "\""),
        "\"",
    )
    combo && group === :line && print(io, " chart:attached-axis=\"secondary-y\"")
    print(io, " chart:class=\"$serclass\">")
    bubble && print(io, "<chart:domain table:cell-range-address=\"", _esc(vals), "\"/>")
    (xy || bubble) &&
        cats !== nothing &&
        print(io, "<chart:domain table:cell-range-address=\"", _esc(cats), "\"/>")
    if pie                                      # each point its own colour, as LibreOffice writes a pie
        for p in 1:_points_of(vals)
            ps = _add_style!(
                o,
                """<style:graphic-properties draw:fill-color="$(_PALETTE[mod1(p, length(_PALETTE))])"/>""",
            )
            print(io, "<chart:data-point chart:style-name=\"$ps\"/>")
        end
    end
    print(io, "</chart:series>")
    _insert_before!(
        o,
        if _tfirst(o, "chart:stock-gain-marker") !== nothing
            "<chart:stock-gain-marker"
        else
            "<chart:wall"
        end,
        String(take!(io)),
    )
    return c
end

# Checks `addSeries`'s options for the chart `o`, before anything is changed.
function _check_series_options(
    o;
    categories,
    name,
    name_ref,
    bubble_sizes,
    markers,
    smooth,
    line,
    color,
    group,
    isline::Bool,
)
    class = _chart_class(o)
    pie = class in ("chart:circle", "chart:ring")
    xy = class == "chart:scatter"
    bubble = class == "chart:bubble"
    name !== nothing &&
        name_ref !== nothing &&
        throw(ODSError("Give the series' `name` or its `name_ref`, not both."))
    bubble &&
        bubble_sizes === nothing &&
        throw(ODSError("A bubble series needs `bubble_sizes`."))
    !bubble &&
        bubble_sizes !== nothing &&
        throw(ODSError("`bubble_sizes` is for bubble charts."))
    bubble &&
        categories === nothing &&
        throw(ODSError("A bubble series needs `categories` (its x values)."))
    if _is_combo(o)
        group in (:column, :line) || throw(
            ODSError("A combo chart's series needs `group = :column` or `group = :line`."),
        )
    else
        group === nothing || throw(ODSError("`group` is for combo charts."))
    end
    if markers !== nothing
        isline || throw(ODSError("Markers are for line, radar and XY series."))
        markers === :picture && throw(
            ODSError(
                "A picture marker needs a picture, which LibreOffice can't take from here.",
            ),
        )
        markers isa Bool ||
            haskey(_MARKERS, markers) ||
            markers in (:none, :auto) ||
            throw(
                ODSError(
                    "Unknown marker `$markers`: use $(join(string.(":", sort!(collect(keys(_MARKERS)))), ", ")), :none or :auto.",
                ),
            )
    end
    smooth === nothing || smooth isa Bool || throw(ODSError("`smooth` is true or false."))
    smooth === nothing || isline || throw(ODSError("`smooth` is for line and XY series."))
    line === nothing || line isa Bool || throw(ODSError("`line` is true or false."))
    line === nothing || xy || throw(ODSError("`line` is for XY (scatter) series."))
    xy &&
        markers === false &&
        line !== true &&
        throw(ODSError("An XY series without markers needs `line = true`."))
    pie &&
        color !== nothing &&
        throw(
            ODSError(
                "A $(class == "chart:ring" ? "doughnut" : "pie")'s points are coloured one by one: `color` is for other charts.",
            ),
        )
    pie && _has_series(o) && throw(ODSError("A pie or doughnut chart has one series."))
    return nothing
end

# Gives the chart its categories, which belong to its x axis: every series' must be the same.
function _chart_categories!(o, cats::AbstractString)
    p = _tfirst(o, "chart:categories")
    now = p === nothing ? nothing : _tget(o, p, "table:cell-range-address")
    if now === nothing
        _add_categories!(o, cats)
    elseif now != cats
        throw(
            ODSError(
                "LibreOffice's categories are the chart's, not a series': this chart's are `$now`.",
            ),
        )
    end
    return nothing
end

# Smooths the chart's lines, or not, for a new series: smoothing is the chart's.
function _chart_smoothing!(o, smooth::Bool)
    plot = _plot_style(o)
    smoothed =
        _style_attr(o, plot, "chart:interpolation"; element="style:chart-properties") ==
        "cubic-spline"
    _has_series(o) &&
        smooth != smoothed &&
        throw(
            ODSError(
                "LibreOffice smooths a chart's lines all or none: this chart's are $(smoothed ? "" : "not ")smooth.",
            ),
        )
    smooth &&
        !smoothed &&
        _set_style_attrs!(o, plot, ["chart:interpolation" => "cubic-spline"])
    return nothing
end

# LibreOffice's name for the symbol of a new series' `markers`, or `"none"`.
function _series_symbol(o, markers)
    (markers === false || markers === :none) && return "none"
    markers === true && return "circle"
    if markers === nothing          # as the chart's
        automatic =
            _style_attr(
                o, _plot_style(o), "chart:symbol-type"; element="style:chart-properties"
            ) == "automatic"
        automatic || return "none"
    end
    markers === nothing || markers === :auto || return _MARKERS[markers]
    return _AUTO_SYMBOLS[mod1(_series_count(o) + 1, length(_AUTO_SYMBOLS))]
end

# Adds the style of a new series: its `color` (or the next one), `symbol` (`nothing` for a chart without
# them), and whether its line is drawn. An XY series without one says so, as LibreOffice's does.
function _new_series_style!(
    c::Chart, o, color, symbol::Union{Nothing,String}, drawn::Bool, xy::Bool
)
    col = if color === nothing
        _new_series_color(o, _series_count(o) + 1)
    else
        first(_color_spec(c.package, color))
    end
    props = Pair{String,String}[]
    if symbol == "none"
        push!(props, "chart:symbol-type" => "none")
    elseif symbol !== nothing
        append!(
            props,
            [
                "chart:symbol-type" => "named-symbol",
                "chart:symbol-name" => symbol,
                "chart:symbol-width" => "0.25cm",
                "chart:symbol-height" => "0.25cm",
            ],
        )
    end
    push!(props, "chart:link-data-style-to-source" => "true")
    chart =
        "<style:chart-properties" * join(" $a=\"$(_esc(b))\"" for (a, b) in props) * "/>"
    graphic = if drawn
        """<style:graphic-properties svg:stroke-width="0.08cm" svg:stroke-color="$col" draw:fill-color="$col">""" *
        "</style:graphic-properties>"
    elseif xy
        """<style:graphic-properties draw:stroke="none" svg:stroke-color="$col" draw:fill-color="$col">""" *
        "</style:graphic-properties>"
    else
        """<style:graphic-properties draw:stroke="none" draw:fill-color="$col"/>"""
    end
    return _add_style!(o, chart * graphic * _TEXT10; datastyle=true)
end

# The colour of a new `k`th series: LibreOffice's for its place, or, when another series has that one,
# the first of LibreOffice's colours not in use (its place's, when all are).
function _new_series_color(o, k::Int)
    used = Set{String}()
    for p in _tall(o, "chart:series")
        st = _tget(o, p, "chart:style-name")
        st === nothing && continue
        for key in ("draw:fill-color", "svg:stroke-color")
            v = _style_attr(o, st, key)
            v === nothing || push!(used, lowercase(v))
        end
    end
    col = _PALETTE[mod1(k, length(_PALETTE))]
    col in used || return col
    j = findfirst(x -> !(x in used), _PALETTE)
    return j === nothing ? col : _PALETTE[j]
end

# A stock chart's series, by position (LibreOffice's): with volume, the first is
# the volume, columns on the primary y axis; the prices (open, low, high, close) follow on the secondary.
function _add_stock_series!(c::Chart, o, vals, name, name_ref, color)
    color === nothing || throw(
        ODSError(
            "A stock chart's prices are drawn as LibreOffice's candlesticks and range line: `color` is for other charts.",
        ),
    )
    volume = _has_secondary_y(o)
    ohlc =
        _tfirst(
            o,
            "style:chart-properties";
            pred=n -> _tattr(n, "chart:japanese-candle-stick") == "true",
        ) !== nothing
    n = _series_count(o)
    nmax = 3 + ohlc + volume
    n < nmax || throw(
        ODSError(
            "This stock chart has its $nmax series: " *
            (volume ? "volume, " : "") *
            (ohlc ? "open, " : "") *
            "low, high, close.",
        ),
    )
    io = IOBuffer()
    print(io, "<chart:series")
    if volume && n == 0
        st = _add_style!(
            o,
            """<style:chart-properties chart:link-data-style-to-source="true"/><style:graphic-properties draw:stroke="none" draw:fill-color="$(_PALETTE[1])"/>""" *
            _TEXT10;
            datastyle=true,
        )
        print(io, " chart:attached-axis=\"primary-y\" chart:style-name=\"$st\"")
    end
    print(io, " chart:values-cell-range-address=\"", _esc(vals), "\"")
    name_ref === nothing ||
        print(io, " chart:label-cell-address=\"", _esc(_odf_range(name_ref, c.sheet)), "\"")
    name === nothing || print(
        io,
        " loext:label-string=\"",
        _esc("\"" * replace(String(name), "\"" => "\"\"") * "\""),
        "\"",
    )
    if volume && n == 0
        print(io, " chart:class=\"chart:bar\"")
    else
        print(io, " chart:attached-axis=\"", volume ? "secondary-y" : "primary-y", "\"")
    end
    print(io, "></chart:series>")
    _insert_before!(o, "<chart:stock-gain-marker", String(take!(io)))
    return c
end

# The style of a pie's x axis, as LibreOffice writes it: reversed, so the slices go clockwise.
function _PIE_X_STYLE(name)
    return """<style:style style:name="$name" style:family="chart" style:data-style-name="N0"><style:chart-properties chart:display-label="true" chart:logarithmic="false" chart:reverse-direction="true" text:line-break="false" chart:link-data-style-to-source="true" chart:axis-position="0"/><style:graphic-properties svg:stroke-color="#b3b3b3"/>""" *
           _TEXT10 *
           "</style:style>"
end

function _add_categories!(o, cats::AbstractString)
    p = _tfirst(o, "chart:axis"; pred=n -> _tattr(n, "chart:name") == "primary-x")
    if p === nothing
        # a pie made without axes (as this package made them before): LibreOffice keeps its categories
        # on its x axis, so it gets one
        _chart_class(o) in ("chart:circle", "chart:ring") || return nothing
        st = _next_style_name(o)
        _tappend!(o, _auto_styles(o), _tfrag1(_PIE_X_STYLE(st)))
        _insert_before!(
            o,
            _has_series(o) ? "<chart:series" : "<chart:wall",
            "<chart:axis chart:dimension=\"x\" chart:name=\"primary-x\" chart:style-name=\"$st\"/>",
        )
        p = _tfirst(o, "chart:axis"; pred=n -> _tattr(n, "chart:name") == "primary-x")
    end
    _check_xml_text(cats)
    cat = XML.Element("chart:categories"; Symbol("table:cell-range-address") => cats)
    # after the axis' title: ODF's order is title, categories, grids
    return _tinsert!(o, p, _axis_title(o, p) === nothing ? 1 : 2, cat)
end

"""
    makeCombo(c::Chart) -> Chart

Makes a `:column`, `:stackedColumn` or `:line` chart of two or more series LibreOffice's column and
line chart: its last series becomes a line on a secondary y axis, the
others clustered columns.
"""
function makeCombo(c::Chart)
    o = _editable(c)
    class = _chart_class(o)
    class in ("chart:bar", "chart:line") ||
        throw(ODSError("`makeCombo` makes a column or line chart a combo chart."))
    _has_secondary_y(o) && throw(ODSError("The chart is already a combo chart."))
    plot = _plot_style(o)
    plotattr(k) = _style_attr(o, plot, k; element="style:chart-properties")
    (plotattr("chart:vertical") == "true" || plotattr("chart:percentage") == "true") &&
        throw(
            ODSError(
                "`makeCombo` makes a column, stacked column or line chart a combo chart."
            ),
        )
    series = _tall(o, "chart:series")
    n = length(series)
    n >= 2 || throw(ODSError("A combo chart needs two series or more."))
    # columns, unstacked; the last series a line on the secondary axis
    _chart_class(o) == "chart:line" &&
        _tset!(o, _chart_el(o), ["chart:class" => "chart:bar"])
    _set_style_attrs!(o, plot, ["chart:stacked" => "false"])
    for (k, p) in enumerate(series)
        if k == n
            _tset!(
                o,
                p,
                ["chart:attached-axis" => "secondary-y", "chart:class" => "chart:line"],
            )
        elseif _tget(o, p, "chart:class") == "chart:line"
            _tset!(o, p, ["chart:class" => "chart:bar"])
        end
    end
    # each series drawn as its group is, in its own colour, as addSeries draws them: the columns
    # filled without an outline, the line stroked (a column's style has no stroke, which hides a line)
    for (j, p) in enumerate(series)
        st = _tget(o, p, "chart:style-name")
        st === nothing && continue
        q = _style_el(o, st)
        q === nothing && continue
        g = _style_prop(o, st, "style:graphic-properties")
        col = something(
            g === nothing ? nothing : _tget(o, g, "draw:fill-color"),
            _PALETTE[mod1(j, length(_PALETTE))],
        )
        gp = _tfrag1(
            if j == n
                """<style:graphic-properties svg:stroke-width="0.08cm" svg:stroke-color="$col" draw:fill-color="$col"/>"""
            else
                """<style:graphic-properties draw:stroke="none" draw:fill-color="$col"/>"""
            end,
        )
        g === nothing ? _tappend!(o, q, gp) : _treplace!(o, g, gp)
    end
    _secondary_y!(o)
    return c
end

"""
    deleteChart(c::AbstractChart) -> Nothing

Removes a chart: its frame and, at the next save, its object. A chart anchored to the page, as a
chart sheet's is, goes too: its sheet stays, without it.
"""
function deleteChart(c::AbstractChart)
    xf = c.package
    _require_writable(xf, "delete a chart")
    f = _frame(c)
    ws = f.ws
    # a chart sheet's chart: its sheet, an ordinary sheet, stays
    if ws.pagecharts !== nothing &&
        (k = findfirst(img -> img.object == c.name, ws.pagecharts)) !== nothing
        deleteat!(ws.pagecharts, k)
        delete!(xf.chartobjs, c.name)
        return nothing
    end
    rc = (row_number(CellRef(f.from)), column_number(CellRef(f.from)))
    # a flat file's own chart: its frame goes at the save (its inline object found there)
    added =
        ws.frames !== nothing &&
        haskey(ws.frames, rc) &&
        any(img -> img.object == c.name, ws.frames[rc].added)
    if !added && xf.container !== nothing && xf.container.zip === nothing
        _editable(c).text = ""
        return nothing
    end
    if ws.frames !== nothing && haskey(ws.frames, rc)
        fe = ws.frames[rc]
        k = findfirst(img -> img.object == c.name, fe.added)
        if k !== nothing
            deleteat!(fe.added, k)
            delete!(xf.chartobjs, c.name)
            _touch_cell!(ws, rc...)
            return nothing
        end
    end
    if _is_page_frame(ws, c.name)                    # the file's, on the page: left out of its `table:shapes`
        _page_gone!(ws, c.name)
        delete!(xf.chartobjs, c.name)
        return nothing
    end
    fe = _frame_edit!(ws, rc...)
    k = findfirst(m -> _href_object(m.first) == c.name, fe.moved)   # a frame a delete moved here
    k === nothing ? push!(fe.objremoved, c.name) : deleteat!(fe.moved, k)
    delete!(xf.chartobjs, c.name)
    _touch_cell!(ws, rc...)
    return nothing
end

function _is_page_frame(ws, name)
    return !(ws.pagegone !== nothing && name in ws.pagegone) &&
           any(ff -> ff.row == 0 && _href_object(ff.xml) == name, _file_frames(ws))
end
function _page_gone!(ws, name)
    return (
        ws.pagegone === nothing && (ws.pagegone = Set{String}()); push!(ws.pagegone, name)
    )
end
