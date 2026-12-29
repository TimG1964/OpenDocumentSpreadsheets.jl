"""
    OpenDocumentSpreadsheets

Read and write OpenDocument spreadsheets (`.ods`, `.fods`, `.ots`) in pure Julia.

The manual is at <https://TimG1964.github.io/OpenDocumentSpreadsheets.jl/dev/>.
"""
module OpenDocumentSpreadsheets

using Dates: Dates
using Parsers: Parsers
import PrecompileTools as PCT
using Tables: Tables
using Unicode: Unicode
using XML: XML
using ZipArchives: ZipArchives
using Printf: @printf
using SHA: sha1                       # protection keys
using Base64: base64encode, base64decode

# The format-independent core, shared in future with XLSX.jl. OpenDocumentSpreadsheets uses it by
# qualified name (`SheetCore.CellRef`), or through the names imported below.
include("core/SheetCore.jl")
using .SheetCore:
    SpreadsheetError,
    readentry_string,
    readentry_prefix,
    CellRange,
    ColumnRange,
    RowRange,
    is_valid_cellname,
    is_valid_cellrange,
    is_valid_column_range,
    is_valid_row_range
# LibreOffice's reference notation (ODFStyle), added to the core's reference types.
include("io/odfrefs.jl")
# The core's public names (CellRef, getdata, DataTable, SheetCellRef, ODSError, …), bound here with
# this package's own documentation.
include("corenames.jl")

# container I/O
include("io/xmltext.jl")
include("io/namespaces.jl")
include("io/container.jl")
include("io/sheetindex.jl")
include("io/prefix.jl")
include("io/taskwriter.jl")
include("io/writer.jl")

# the read model; full cell styles
include("styles/cellstyle.jl")
include("model/styleindex.jl")
include("model/textpool.jl")
include("model/cells.jl")
include("model/sheetreader.jl")
include("model/sheetscan.jl")
include("styles/formats.jl")
include("model/indexmap.jl")
include("model/editstate.jl")
include("model/workbook.jl")
include("model/access.jl")
include("model/rows.jl")
include("model/tables.jl")
include("model/richtext.jl")
include("formula/openformula.jl")
include("formula/uiformula.jl")
include("formula/refs.jl")

# the write path
include("write/values.jl")
include("styles/stylesheet.jl")
include("styles/sheetformats.jl")
include("write/edit.jl")
include("styles/targets.jl")
include("styles/cellformat.jl")
include("styles/numberstyle.jl")
include("styles/format.jl")
include("styles/merge.jl")
include("styles/layout.jl")
include("styles/named.jl")
include("write/lines.jl")
include("write/xmlout.jl")
include("write/rewrite.jl")
include("write/cellextras.jl")
include("write/objects.jl")
include("write/rowparts.jl")
include("write/patch.jl")
include("write/patchmap.jl")
include("write/xmlparts.jl")
include("write/settings.jl")
include("write/sheetops.jl")
include("write/names.jl")
include("write/sheetprops.jl")
include("write/groups.jl")
include("write/views.jl")
include("write/protection.jl")
include("write/printing.jl")
include("write/docprops.jl")
include("write/hyperlinks.jl")
include("write/richtext.jl")
include("write/notes.jl")
include("write/images.jl")
include("write/validation.jl")
include("write/dbtables.jl")
include("write/tablecolumns.jl")
include("write/conditional.jl")
include("write/sparklines.jl")
include("write/cfrules.jl")
include("write/collate.jl")
include("write/autofilter.jl")
include("write/sort.jl")
include("write/formularesults.jl")
include("write/save.jl")
include("write/convert.jl")         # saving in the other container form
include("write/stream.jl")
include("write/writetable.jl")
include("write/fileforms.jl")      # the cell-level functions' file forms

include("aliases.jl")               # XLSX.jl's names the consistency rules renamed

# Charts: a submodule, as in XLSX.jl. Bound here: the chart names XLSX.jl binds at
# its top level, and the sparklines, which are a sheet's (cells), not a chart's.
include("charts/Charts.jl")
using .Charts:
    Charts,
    AbstractChart,
    Chart,
    ChartEx,
    ChartRef,
    ChartSeries,
    SchemeColor,
    getChartSchema,
    getChartType,
    getCharts,
    getChart,
    getChartData,
    getChartRanges,
    addSparklines,
    getSparklines,
    deleteSparklines

export
    # files and worksheets
    ODSFile,
    readods,
    openods,
    newods,
    writeods,
    saveods,
    Worksheet,
    sheetnames,
    sheetcount,
    hassheet,
    addsheet!,
    # cells and data
    CellRef,
    SheetCellRef,
    row_number,
    column_number,
    eachtablerow,
    readdata,
    getdata,
    gettable,
    readtable,
    readto,
    gettransposedtable,
    readtransposedtable,
    iserror,
    geterror,
    setdata!,
    setFormula,
    clearFormulaValues,
    writetable,
    writetable!,
    streamods,
    writerow!,
    writerows!,
    # formats
    setFont,
    setBorder,
    setFill,
    setAlignment,
    RichTextString,
    RichTextRun,                # rich text, as XLSX.jl exports them
    setFormat,
    setUniformFormat,
    setUniformFont,
    setUniformBorder,
    setUniformFill,
    setUniformAlignment,
    setUniformStyle,
    getMergedCells,
    isMergedCell,
    getMergedBaseCell,
    mergeCells,
    deleteMergedCells,
    setColumnWidth,
    setRowHeight,
    autofitColumns,
    setCellStyle,
    addCellStyle,
    # sheets
    insertRows,
    insertColumns,
    deleteRows,
    deleteColumns,
    renamesheet!,
    deletesheet!,
    copysheet!,
    movesheet!,
    addDefinedName,
    deleteDefinedName,
    deleteAllDefinedNames,
    setRowHidden,
    setColumnHidden,
    setSheetVisibility,
    setTabColor,
    deleteTabColor,
    groupRows,
    groupColumns,
    ungroupRows,
    ungroupColumns,
    freezePanes,
    splitFreeze,
    splitPanes,
    deletePanes,
    setSheetView,
    protectSheet,
    unprotectSheet,
    setCellProtection,
    protectWorkbook,
    unprotectWorkbook,
    setPageSetup,
    setPageMargins,
    setPrintOptions,
    setPrintArea,
    deletePrintArea,
    setPrintTitles,
    deletePrintTitles,
    setHeaderFooter,
    deleteHeaderFooter,
    headerFooterField,
    headerFooterFont,
    setDocumentProperties,
    setCustomProperty,
    deleteCustomProperty,
    # rich objects
    addHyperlink,
    deleteHyperlink,
    addComment,
    deleteComment,
    addThreadedComment,
    addThreadedReply,
    setThreadedCommentResolved,
    deleteThreadedComment,
    addImage,
    deleteImage,
    addDataValidation,
    deleteDataValidation,
    addtable!,
    deletetable!,
    settotals!,
    gettotals,
    deletetotals!,
    appendtable!,
    gettablerange,
    renamecolumn!,
    resizetable!,
    addtablecolumn!,
    setAutoFilter,
    deleteAutoFilter,
    setConditionalFormat,
    # sparklines
    addSparklines,
    getSparklines,
    deleteSparklines

@static if VERSION >= v"1.11"
    eval(
        Meta.parse(
            "public getcell, getcellrange, getFormula, getArrayFormulas, getSpillRanges, getRichTextString, get_dimension, ODSError, Cell, EmptyCell, DataTable, TableRow, TableRowIterator, SheetRow, StreamWriter, StreamSheet, " *
            "getFont, getBorder, getFill, getAlignment, getFormat, getText, getDefaultFont, CellFont, CellFill, CellBorder, CellAlignment, CellFormat, getColumnWidth, getRowHeight, getCellStyle, " *
            "getDefinedNames, getAllDefinedNames, DefinedName, isRowHidden, isColumnHidden, getSheetVisibility, getTabColor, getRowOutlineLevel, getColumnOutlineLevel, getSheetView, " *
            "isSheetProtected, getSheetProtection, getCellProtection, isWorkbookProtected, getWorkbookProtection, " *
            "getPageSetup, getPageMargins, getPrintOptions, getPrintArea, getPrintTitles, getHeaderFooter, " *
            "getDocumentProperties, getCustomProperty, getCustomProperties, " *
            "getHyperlink, getHyperlinks, getComment, getComments, getThreadedComment, getThreadedComments, getImages, getDataValidation, getDataValidations, " *
            "Table, TableStyleInfo, table, tables, getAutoFilter, getConditionalFormats, deleteConditionalFormats, setColoredDataBars, " *
            "removeAutoFilter, removeHeaderFooter, removeMergedCells, removePanes, removePrintArea, removePrintTitles, removeTabColor, removetotals!, clearConditionalFormats, " *
            "Charts, AbstractChart, Chart, ChartEx, ChartRef, ChartSeries, SchemeColor, getChartSchema, getChartType, getCharts, getChart, getChartData, getChartRanges",
        ),
    )
end

include("precompile.jl")

end # module
