```@meta
CurrentModule = OpenDocumentSpreadsheets.Charts
```

# Creating charts

## A first chart

[`addChart`](@ref) makes a chart over a range of cells, and [`addSeries`](@ref) adds its series:

```julia
using OpenDocumentSpreadsheets
using OpenDocumentSpreadsheets.Charts

ods = newods("Data")
sh = ods["Data"]
sh["A1"] = "Month"; sh["B1"] = "North"; sh["C1"] = "South"
for (i, m) in enumerate(["Jan", "Feb", "Mar", "Apr", "May", "Jun"])
    sh[i+1, 1] = m; sh[i+1, 2] = 10i; sh[i+1, 3] = 40 - 5i
end

c = addChart(sh, :column; anchor = "E2:L18", title = "Sales", xtitle = "Month", ytitle = "£k")
addSeries(c, "B2:B7"; categories = "A2:A7", name_ref = "B1")
addSeries(c, "C2:C7"; categories = "A2:A7", name_ref = "C1")
writeods("sales.ods", ods)
```

```@raw html
<!-- shot: chart_first cells=12x19 -->
```
![Six months of sales for North and South in columns A to C, and beside them a column chart titled Sales with blue columns for North, orange for South, the months along the x axis titled Month, and a y axis titled £k](../images/chart_first.png)

The frame sits in the anchor's first cell and resizes with its cells up to the last. A series takes
its values, and optionally its categories and its name, as references: `"B2:B7"` on the chart's
sheet, or `"Data.B2:B7"` on another. [`setSeriesName`](@ref) changes a series' name later, to text or
to what a cell holds.

A chart's handle (`c`) stays valid as the file changes: when the chart's sheet is renamed or rows are
inserted above it, `c.sheet`, `c.from` and `c.to` give where it is now, and a reference without a sheet
is to the chart's sheet as it is now called.

## The kinds

| Kind | |
|---|---|
| `:column`, `:stackedColumn`, `:percentStackedColumn` | vertical bars |
| `:bar`, `:stackedBar`, `:percentStackedBar` | horizontal bars |
| `:line`, `:lineMarkers`, `:stackedLine`, `:percentStackedLine`, `:stackedLineMarkers`, `:percentStackedLineMarkers` | lines, with or without symbols |
| `:area`, `:stackedArea`, `:percentStackedArea` | areas |
| `:pie`, `:doughnut`, `:pieOfPie`, `:barOfPie` | pies |
| `:scatter`, `:bubble` | XY charts |
| `:radar`, `:filledRadar` | LibreOffice's net charts |
| `:combo` | columns and lines |
| `:stock`, `:stockOHLC`, `:stockVolume`, `:stockVolumeOHLC` | LibreOffice's stock charts |
| `:histogram` | a histogram (see [below](#Histograms)) |

```julia
ods = newods("Kinds")
kinds = ods["Kinds"]
kinds["A1:C1"] = ["x" "a" "b"]
for i in 1:6
    kinds[i+1, 1] = i; kinds[i+1, 2] = i^2 / 4 + 2; kinds[i+1, 3] = 8 - i
end
for (n, (kind, anchor)) in enumerate([(:column, "E1:J14"), (:stackedBar, "K1:P14"), (:lineMarkers, "Q1:V14"),
                                      (:pie, "E16:J29"), (:scatter, "K16:P29"), (:area, "Q16:V29")])
    ch = addChart(kinds, kind; anchor, title = string(kind))
    if kind === :scatter
        addSeries(ch, "B2:B7"; categories = "A2:A7", name_ref = "B1")
        addSeries(ch, "C2:C7"; categories = "A2:A7", name_ref = "C1")
    elseif kind === :pie
        addSeries(ch, "B2:B7"; categories = "A2:A7", name_ref = "B1")
    else
        addSeries(ch, "B2:B7"; categories = "A2:A7", name_ref = "B1")
        addSeries(ch, "C2:C7"; categories = "A2:A7", name_ref = "C1")
    end
end
```

```@raw html
<!-- shot: chart_kinds cells=22x30 zoom=60 -->
```
![Six charts of the same data in a grid, each titled with its kind: column, stackedBar, lineMarkers, pie, scatter and area](../images/chart_kinds.png)

## Combo charts

[`makeCombo`](@ref) makes a column or line chart of two or more series LibreOffice's column and line
chart: its last series becomes a line on a secondary y axis, the others columns.

```julia
ods = newods("Units")
units = ods["Units"]
units["A1:C1"] = ["Quarter" "Units" "Margin"]
units["A2:C5"] = ["Q1" 120 0.21; "Q2" 150 0.24; "Q3" 135 0.19; "Q4" 180 0.27]
c = addChart(units, :column; anchor = "E2:L18", title = "Units and margin")
addSeries(c, "B2:B5"; categories = "A2:A5", name_ref = "B1")
addSeries(c, "C2:C5"; categories = "A2:A5", name_ref = "C1")
makeCombo(c)
```

```@raw html
<!-- shot: chart_combo cells=12x19 -->
```
![A combo chart titled Units and margin: units as blue columns against the left axis, and margin as an orange line against a second axis on the right](../images/chart_combo.png)

## Histograms

A histogram counts the values of one series that fall in each bin, as the Histogram Chart type of
LibreOffice's Insert ▸ Chart does:

```julia
ods = newods("Heights")
heights = ods["Heights"]
heights["A1"] = "Height (cm)"
for i in 1:200
    heights[i+1, 1] = round(170 + 9 * sin(i) * cos(i / 7) + 4 * sin(i / 3); digits = 1)
end
h = addChart(heights, :histogram; anchor = "C2:J18")
addSeries(h, "A2:A201"; name_ref = "A1")
setSeriesBinning(h, 1; binCount = 8)
```

```@raw html
<!-- shot: histogram cells=11x19 -->
```
![A column of 200 heights, and beside it a histogram of them in eight bins, the bars touching, tallest in the middle](../images/histogram.png)

Bins are set by their width (`binSize`) or count (`binCount`). `underflow` and `overflow` gather the
values up to one number, and above another, in one bin each:
`setSeriesBinning(h, 1; binSize = 2, underflow = 160, overflow = 180)`. LibreOffice shows those two bins from
version 27.2, and earlier versions draw the histogram without them. Versions before 27.2 also label the bars
with the ranges of LibreOffice's automatic bins, not those of the bins they draw.

In the file a histogram is an ordinary chart, and it is formatted and read as a column chart is: its
colours, titles, legend, labels and axes (see [Formatting charts](formatting.md)). Its bins have
functions of their own (`setSeriesBinning`, `getSeriesBinning`), and its handle is a
[`ChartEx`](@ref). A histogram takes the titles (`title`, `subtitle`, `xtitle`, `ytitle`) and one
series, with no categories.

```julia
setSeriesFill(h, 1, "70AD47")                # green bars
setAxisTitleText(h, :x, "Height (cm)")
setLegendPos(h, :b)
```

## Chart sheets

A chart sheet is a sheet that holds only a chart, anchored to the page. Give `addChart` the file and
a `sheetname`, rather than a sheet and an anchor:

```julia
c = addChart(ods, :column; sheetname = "Chart", title = "Heights")
addSeries(c, "Heights.A2:A21"; name_ref = "Heights.A1")
```

It is an ordinary sheet in the file, so its references name their sheet: `"Heights.A2:A21"`.
`addChart(ods, :histogram; sheetname)` makes a histogram on a sheet of its own.

## LibreOffice's options

`addChart` takes LibreOffice's chart options too:
- `subtitle`;
- `threeD` and `deep`, for a 3-D chart;
- `dataTable`, a table of the data under the plot;
- `interpolation`: smooth, B-spline and stepped lines;
- `emptyCells` (leave a gap, plot zero, or join over) and `includeHidden`;
- `sortByX`, for an XY chart;
- `startAngle`, for a pie;
- `data` and `seriesIn`, as LibreOffice's chart wizard: the series of a whole range at once.

```julia
c = addChart(sh, :line; anchor = "E20:L36", data = "A1:C7", seriesIn = :columns,
             interpolation = :stepStart, subtitle = "Stepped lines")
```

LibreOffice's model shows in a few rules:
- A chart's categories are its x axis's: every series of a non-XY chart shares them.
- Smoothing is the chart's: all its lines or none.
- Titles are text.

[`deleteChart`](@ref) removes a chart and its frame, a chart anchored to the page too: a chart sheet
stays, without its chart.

## Changing a chart

A chart made here, or one of a file's own, can be changed later: the cells a series plots
([`setSeriesRange`](@ref)), its name ([`setSeriesName`](@ref)), its series ([`deleteSeries`](@ref)), and
where it is ([`setChartAnchor`](@ref)):

```julia
setSeriesRange(c, 1; values = "B2:B5", categories = "A2:A5")   # the first four months
deleteSeries(c, 2)
setChartAnchor(c, "E20:P40")
```

The other series keep their colours and formatting. A chart anchored to the page, as a chart sheet's
is, is anchored to the cells from then on. A flat file's (`.fods`) own charts can't be moved.

LibreOffice keeps a copy of each chart's data in the chart, for programs that show a chart without
its cells. Charts made here have none, and changing cells leaves a file's own charts with an old one.
[`refreshChartData`](@ref) writes it from the cells now, for a chart, a sheet or a file. Call it after
the last change:

```julia
refreshChartData(ods)          # every chart in the file
```

## Not available

LibreOffice can't store these, so asking for one is an error that says why: titles that follow a
cell, and categories of a series' own.

LibreOffice has no waterfall, funnel, treemap, sunburst, Pareto or box and whisker charts, so there
are no such kinds.
