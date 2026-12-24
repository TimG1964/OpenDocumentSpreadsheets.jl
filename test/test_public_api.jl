# OpenDocumentSpreadsheets uses only the public API of Julia and of its dependencies (the user's rule,
# 2026-11-18), and its imports are explicit and current: ExplicitImports.jl checks the names,
# and a scan below checks field access on library types, which ExplicitImports does not.
import ExplicitImports as EI

# Documented API that its owner does not mark with `public` (checked on Julia 1.11+):
const DOCUMENTED_NOT_MARKED = (
    :HasLength,
    :SizeUnknown,               # Base: the iteration interface (manual: Interfaces, IteratorSize)
    # Meta.parse, Dates.format, Unicode.normalize and Iterators.reverse: in the manual, but not
    # marked public in Julia 1.11 (`normalize`: nor in 1.12):
    (VERSION < v"1.12" ? (:parse, :format, :reverse) : ())...,
    (VERSION < v"1.13" ? (:normalize,) : ())...,
    :CompoundPeriod,
    :value,                # Dates: in the Dates manual and API reference
    # Tables.jl does not use `public`; these are its documented interface:
    :istable,
    :rows,
    :columns,
    :getcolumn,
    :columnnames,
    :schema,
    :Schema,
    :rowaccess,
    :columnaccess,
    :columntable,
    :Columns,
    :CopiedColumns,
    :AbstractColumns,
    # Parsers.jl 2 (allowed by compat; CI has a job for it) documents `Parsers.tryparse` in
    # its README but marks nothing `public`; Parsers.jl 3 marks it public:
    (pkgversion(OpenDocumentSpreadsheets.Parsers) < v"3" ? (:tryparse,) : ())...,
    # XML.jl 0.4 documents `XML.write` and its `pretty` keyword in its README (*Writing*) but doesn't
    # mark it public. Its public writer, `show`, indents, which changes LibreOffice's text:
    :write,
)
# The StyledStrings extension, which ExplicitImports checks with the package once it is loaded.
# StyledStrings doesn't yet make public what turning faces into runs needs
# (JuliaLang/StyledStrings.jl#134), and only these are allowed; the extension also reaches the
# package's own hooks. When StyledStrings marks one public, the test that expects it not to be fails:
# then drop it here.
using StyledStrings: StyledStrings
const STYLED_INTERNALS = (:getface, :load_customisations!, :HTML_BASIC_COLORS, :rgbcolor)
const STYLED_HOOKS = (:_rich, :_set_cell!, :_stream_cell!)
# StyledStrings claims Base's annotated strings as its API (`AnnotatedString`, `annotations`).
const VIA_OWNERS_SKIP = (Base => Core, StyledStrings => Base)

# Imported only to be re-exported (declared `public` in OpenDocumentSpreadsheets on Julia 1.11+; on 1.10
# nothing marks them as used):
const REEXPORTED = (
    # the chart names XLSX.jl also binds at its top level
    :AbstractChart,
    :Chart,
    :ChartEx,
    :ChartRef,
    :ChartSeries,
    :getChart,
    :getChartData,
    :getChartRanges,
    :getChartSchema,
    :getChartType,
    :getCharts,
    :SchemeColor,
    :addSparklines,
    :getSparklines,
    :deleteSparklines,
)

@testset "explicit imports" begin
    @test Base.get_extension(OpenDocumentSpreadsheets, :StyledStringsExt) isa Module
    @test EI.check_no_implicit_imports(OpenDocumentSpreadsheets) === nothing
    @test EI.check_no_stale_explicit_imports(
        OpenDocumentSpreadsheets; ignore=REEXPORTED
    ) === nothing
    @test EI.check_all_explicit_imports_via_owners(
        OpenDocumentSpreadsheets; skip=VIA_OWNERS_SKIP
    ) === nothing
    @test EI.check_all_qualified_accesses_via_owners(
        OpenDocumentSpreadsheets; skip=VIA_OWNERS_SKIP
    ) === nothing
    @test EI.check_no_self_qualified_accesses(OpenDocumentSpreadsheets) === nothing
    if VERSION >= v"1.11"
        @test EI.check_all_explicit_imports_are_public(OpenDocumentSpreadsheets) === nothing
        @test EI.check_all_qualified_accesses_are_public(
            OpenDocumentSpreadsheets;
            ignore=(DOCUMENTED_NOT_MARKED..., STYLED_INTERNALS..., STYLED_HOOKS...),
        ) === nothing
        # still not public: the day one is, this fails, and it leaves STYLED_INTERNALS
        for n in STYLED_INTERNALS
            isdefined(StyledStrings, n) &&
                @test (n, Base.ispublic(StyledStrings, n)) == (n, false)
        end
    end
end

@testset "no field access on library types" begin
    # XML.jl's Cursor (use XML.nodetype / XML.depth), IOBuffer and SubString internals
    src = joinpath(dirname(@__DIR__), "src")
    for (dir, _, files) in
        (walkdir(src)..., walkdir(joinpath(dirname(@__DIR__), "ext"))...),
        f in files

        endswith(f, ".jl") || continue
        text = read(joinpath(dir, f), String)
        for pat in (
            r"\b(c|ch|el)\.(nodetype|depth|held|token|st)\b",
            r"\.(offset|ncodeunits)\b(?!\()",
            r"\bbuf\.(data|size|ptr)\b",
            r"\bio\.(data|size|ptr)\b",
            r"\bsourcetext\([^)]*\)\.string\b",
        )
            hits = [m.match for m in eachmatch(pat, text)]
            isempty(hits) || @info "field access" f hits
            @test isempty(hits)
        end
    end
end

@testset "XLSX.jl's names kept as aliases" begin
    O = OpenDocumentSpreadsheets
    # one removal verb
    for (old, new) in (
        :removeAutoFilter => :deleteAutoFilter,
        :removeHeaderFooter => :deleteHeaderFooter,
        :removeMergedCells => :deleteMergedCells,
        :removePanes => :deletePanes,
        :removePrintArea => :deletePrintArea,
        :removePrintTitles => :deletePrintTitles,
        :removeTabColor => :deleteTabColor,
        :removetotals! => :deletetotals!,
        :clearConditionalFormats => :deleteConditionalFormats,
    )
        @test getfield(O, old) === getfield(O, new)
        @test !Base.isexported(O, old)
        VERSION >= v"1.11" && @test Base.ispublic(O, old)
    end
end
