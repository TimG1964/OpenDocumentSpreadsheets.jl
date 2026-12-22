```@meta
CurrentModule = OpenDocumentSpreadsheets.Charts
```

# API reference: charts

Charts are LibreOffice's embedded chart objects. The chart functions are in a submodule:

```julia
using OpenDocumentSpreadsheets.Charts
```

A few names are also available at the top level: `getCharts`, `getChart`, `getChartData`,
`getChartRanges`, `getChartType`, `getChartSchema` and the chart types.

The functions read a chart as it is now: after the edits and structural operations made since the file
was read. A series' values are read from its cells, as LibreOffice draws them.

```@docs
Charts
```

## Creating charts

A chart added here takes LibreOffice's default look (its colours, symbols, fonts and legend). It is a
frame anchored in its first cell and resizing with its cells, and its references follow inserts,
deletes and sheet operations as LibreOffice moves them.

```@docs
addChart
addSeries
makeCombo
deleteChart
```

## Histograms and chart sheets

`addChart(…, :histogram)` makes a histogram, and `addSeries` adds its one series; its handle is a
`ChartEx`. `addChartEx` makes the same chart in one call; the other kinds it names are charts
LibreOffice doesn't have, so asking for them is an error. A chart sheet is an ordinary sheet holding
one chart anchored to the page.

```@docs
addChartEx
addChart(::OpenDocumentSpreadsheets.ODSFile, ::Symbol)
setSeriesBinning
getSeriesSubtotals
ChartExDimension
ChartExData
ChartExBinning
```

## Changing formatting

The setters change LibreOffice's chart styles, for charts added here and for a file's own charts.
Each returns the chart, and `:inherit` removes a setting. What LibreOffice can't store is an error: compound lines, joins and miter limits; a marker's own fill or border; bubble-size labels;
text capitals, kerning sizes and outlines; a minor unit that doesn't divide the major one. Theme colours
are resolved against the document's theme: LibreOffice keeps colours in a chart, not links to the
theme. A line, XY or radar series has one colour, its line's and its symbols'.

```@docs
setSeriesFill
setSeriesLine
setMarker
setLabelFlag
setLabelText
setChartTitleText
setChartTitleTextProp
setLegendPos
setPlotAreaLine
setAxisScaling
setGroupGapWidth
SchemeColor
```

### Trendlines, error bars and more

Trendlines and error bars, explosion and axis label arrangement. `addChart`'s own options (stock charts, interpolation, empty and hidden cells, the data table,
the chart wizard's `data` and `seriesIn`) are under [`addChart`](@ref).

```@docs
addSeriesTrendline
setSeriesErrorBars
setSeriesExplosion
setAxisLabelArrangement
getSeriesExplosion
getAxisLabelArrangement
getLabelDeleted
```

## Changing charts already made

A series' cells and name, deleting a series, moving a chart, and its fills and label positions, for
charts added here and for a file's own charts, and the copy of its data a chart keeps.

```@docs
setSeriesRange
getChartDispBlanksAs
setChartDispBlanksAs
deleteSeries
setChartAnchor
setPlotAreaFill
setDataLabelPosition
refreshChartData
```

## Finding charts

```@docs
getCharts
getChart
getChartSchema
getChartKind
getChartType
getChartTypes
getChartGroups
getChartTitle
```

## Series and data

```@docs
getChartSeries
getChartRanges
getChartData
getChartSeriesCount
getSeriesName
setSeriesName
iserror(::ChartRef)
```

## Reading formatting

A chart's formatting is read from LibreOffice's chart styles into the types the setters take. Fields
LibreOffice has no value for are `nothing`.

### Titles, legend and chart

```@docs
getChartTitleText
getChartTitleShapeProps
getChartTitleRef
getLegendPos
getLegendOverlay
getLegendShapeProps
getLegendEntryDeleted
getPlotAreaShapeProps
```

### Series, points and labels

```@docs
getSeriesShapeProps
getSeriesMarker
getSeriesGroup
getSeriesDataPoints
getDataPointShapeProps
getSeriesDataLabels
getDataLabelTextProps
getLabelFlag
getSeriesFill
getLabelTextProp
```

### Trendlines, error bars and groups

```@docs
getSeriesTrendlines
getSeriesErrorBars
getGroupDropLines
getGroupUpDownBars
getGroupGapWidth
getGroupLabelTextProps
```

### Axes

```@docs
getChartAxes
getChartAxis
getAxisShapeProps
getAxisTitle
getAxisGridlines
getAxisPartner
getAxisNumberFormatCode
getAxisMajorTickMark
getAxisTickLabelPos
getAxisOrientation
getAxisCrosses
getAxisMajorUnit
getAxisLabelAlign
hasFill
```

## Types

```@docs
AbstractChart
Chart
ChartEx
ChartRef
ChartSeries
ChartRange
ChartRanges
ChartGroup
ChartAxis
ChartDataPoint
ChartDataLabel
ChartMarker
ChartTrendline
ChartErrorBars
ChartUpDownBars
ColorSpec
DrawingColor
DrawingFill
DrawingLine
DrawingShapeProps
DrawingRunProps
DrawingParaProps
DrawingRun
DrawingParagraph
DrawingBodyProps
DrawingText
Effective
FormatSite
```

## What stays the same between versions

Between versions Julia's package manager treats as compatible, OpenDocumentSpreadsheets.jl keeps the
names and arguments of the chart functions on these pages, the names of the types above, the fields
their docstrings describe, and the keyword constructors shown there.

These may change in any version, compatible or not, so don't rely on them:

- the `raw` field of a type, and the `container` and `props` of a [`FormatSite`](@ref), which hold
  the file's own XML or styles;
- building a type from a plain list of all its fields, since a new version may add fields;
- anything in `OpenDocumentSpreadsheets.Charts` that isn't in this manual.

Settings that are one of a fixed list of words, such as a line's `dash` or a font's `under`, are
`Symbol`s, as the setters take them. Names anyone can give, such as a font's or a hatch's, are
`String`s.

## Deprecated

These still work, with a warning when Julia is started with `--depwarn=yes`, and will be removed.

```@docs
getChartLegend
getLabelPosition
```

## Sparklines

Sparklines are LibreOffice's sparkline groups. The functions are in the main module
(`addSparklines`, not `Charts.addSparklines`). A sparkline follows its cell through inserts and deletes,
and its data moves as a chart's does.

```@docs
addSparklines
getSparklines
deleteSparklines
```
