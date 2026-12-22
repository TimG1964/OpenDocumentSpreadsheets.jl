# The API is XLSX.jl's, with the differences listed here and no others: `data/xlsx-api.txt` holds
# XLSX.jl's public names and their keywords (`data/xlsx-api.jl` makes it), and a name or keyword that
# is in it but neither here nor listed below fails. records/api-divergence.md gives the reasons in
# full, and the guide's *Coming from XLSX.jl* page tells users.
include("api_keywords.jl")

# XLSX.jl's name => this package's
const _PARITY_RENAMED = Dict(
    :XLSXFile => :ODSFile,
    :XLSXError => :ODSError,
    :readxlsx => :readods,
    :openxlsx => :openods,
    :newxlsx => :newods,
    :writexlsx => :writeods,
    :savexlsx => :saveods,
    :streamxlsx => :streamods,
)

# Not here, by reason
const _PARITY_ABSENT = Set([
    # an error is the text LibreOffice shows (`geterror`)
    :CellErrorType,
    :XL_DIV0,
    :XL_NA,
    :XL_NAME,
    :XL_NULL,
    :XL_NUM,
    :XL_REF,
    :XL_SPILL,
    :XL_VALUE,
    # the workbook is part of the file
    :Workbook,
    # LibreOffice has no pictures or checkboxes in cells, no calculated columns, and keeps no
    # ignored errors
    :CellImage,
    :getCellImage,
    :getCellImages,
    :setCheckbox,
    :hasCheckbox,
    :getCheckboxes,
    :deleteCheckbox,
    :removeCheckbox,
    :setcalculatedcolumn!,
    :getcalculatedcolumn,
    :setIgnoredErrors,
    :getIgnoredErrors,
    :deleteIgnoredErrors,
    :removeIgnoredErrors,
    # not offered yet: text boxes and shapes, and opening templates
    :addShape,
    :addTextBox,
    :getShapes,
    :deleteShape,
    :opentemplate,
])

# Keywords not here
const _PARITY_KEYWORDS = Set([
    :get_external_refs,             # Excel numbers its links to other files; LibreOffice doesn't
    :read_cached_values,            # a chart's values are read from its cells
    :pareto,                        # LibreOffice has no Pareto charts
    :shared_strings,                # an OpenDocument file has no table of shared strings
    :update_timestamp,              # a new file isn't made from a template with an old date
])
# the points of Excel's newer charts, which LibreOffice lacks: `setSeriesFill(c, i, color; point)`
const _PARITY_POINT = r"^setSeries(Fill|Line)"

@testset "XLSX.jl's API, but for the listed differences" begin
    keywords = api_keywords(joinpath(pkgdir(OpenDocumentSpreadsheets), "src"))
    lines = readlines(joinpath(@__DIR__, "data", "xlsx-api.txt"))
    @test length(lines) > 400
    missing_names, stale, missing_keywords = String[], String[], String[]
    for line in lines
        words = split(line)
        mod =
            words[1] == "XLSX" ? OpenDocumentSpreadsheets : OpenDocumentSpreadsheets.Charts
        name = Symbol(words[2])
        here = get(_PARITY_RENAMED, name, name)
        if !isdefined(mod, here)
            name in _PARITY_ABSENT || push!(missing_names, words[2])
            continue
        end
        name in _PARITY_ABSENT && push!(stale, words[2])
        # (before 1.11 `names` gives the exported names only)
        VERSION >= v"1.11" && !(here in names(mod)) && push!(missing_names, words[2])
        known, more = get(keywords, here, (Set{Symbol}(), false))
        more && continue                    # it passes its keywords on: they can't be read here
        for k in Symbol.(words[3:end])
            k in known ||
                k in _PARITY_KEYWORDS ||
                (k === :point && occursin(_PARITY_POINT, words[2])) ||
                push!(missing_keywords, "$(words[2]): $k")
        end
    end
    @test missing_names == String[]
    @test stale == String[]                 # listed as absent, but here
    @test missing_keywords == String[]
end
