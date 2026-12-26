# A file that was read, saved in the other container form: zipped (.ods/.ots) as
# flat XML (.fods), and flat as zipped.
# What a test expects to warn, kept from the output (a passing test of its own).
_quiet(f) = @test_logs match_mode = :any f()
const O_CV = OpenDocumentSpreadsheets
const CONV = joinpath(DATA, "convert")
_cv(name) = joinpath(CONV, name)

# What the getters read of a file: values, formulas and formats of the first cells, and every sheet and
# file feature. Pictures without their part names, which each form gives as it stores them.
function _snapshot(xf)
    g(f) =
        try
            f()
        catch e
            "error: " * string(typeof(e))
        end
    out = Any[O_CV.sheetnames(xf)]
    for s in O_CV.sheetnames(xf)
        ws = xf[s]
        d = g(() -> O_CV.get_dimension(ws))
        push!(out, s, d)
        if d isa SheetCore.CellRange
            r2 = min(d.stop.row_number, 40)
            c2 = min(d.stop.column_number, 20)
            for r in 1:r2, c in 1:c2
                ref = SheetCore.CellRef(r, c)
                push!(
                    out,
                    g(() -> ws[r, c]),
                    g(() -> O_CV.getFormula(ws, ref)),
                    g(() -> O_CV.getFont(ws, ref)),
                    g(() -> O_CV.getFill(ws, ref)),
                    g(() -> O_CV.getBorder(ws, ref)),
                    g(() -> O_CV.getFormat(ws, ref)),
                    g(() -> O_CV.getText(ws, ref)),
                )
            end
        end
        push!(
            out,
            g(() -> O_CV.getMergedCells(ws)),
            g(() -> O_CV.getArrayFormulas(ws)),
            g(() -> O_CV.getSpillRanges(ws)),
            g(() -> O_CV.getDataValidations(ws)),
            g(() -> O_CV.getConditionalFormats(ws)),
            g(() -> O_CV.getHyperlinks(ws)),
            g(() -> O_CV.getComments(ws)),
            g(() -> [(i.from, i.to, i.alt, i.description) for i in O_CV.getImages(ws)]),
            g(() -> O_CV.getSparklines(ws)),
            g(() -> O_CV.getSheetView(ws)),
            g(() -> O_CV.getPageSetup(ws)),
            g(() -> O_CV.getHeaderFooter(ws)),
            g(() -> O_CV.getTabColor(ws)),
            g(() -> O_CV.getSheetVisibility(ws)),
            g(() -> O_CV.getAutoFilter(ws)),
            g(() -> O_CV.getSheetProtection(ws)),
            g(() -> [O_CV.getColumnWidth(ws, c) for c in 1:6]),
            g(() -> [O_CV.getRowHeight(ws, r) for r in 1:6]),
        )
    end
    push!(
        out,
        g(() -> O_CV.getAllDefinedNames(xf)),
        g(() -> [O_CV.gettablerange(xf, t) for t in O_CV.tables(xf)]),
        g(() -> O_CV.getDocumentProperties(xf)),
        g(() -> O_CV.getCustomProperties(xf)),
        g(() -> O_CV.getWorkbookProtection(xf)),
    )
    for c in g(() -> O_CV.Charts.getCharts(xf))
        c isa String && (push!(out, c); break)
        push!(
            out,
            g(() -> O_CV.Charts.getChartKind(c)),
            g(() -> Tables.columntable(O_CV.Charts.getChartData(c))),
            g(() -> O_CV.Charts.getChartRanges(c)),
        )
    end
    return map(_cvplain, out)
end
_snap(path) = _snapshot(openods(path))
function _unnamed(s)
    return [
        if x isa Tuple &&
            length(x) == 2 &&
            x[1] isa Symbol &&
            startswith(string(x[1]), "Cell")
            (x[1], Base.tail(x[2]))
        elseif x isa NamedTuple && haskey(x, :modified)
            Base.structdiff(x, NamedTuple{(:modified,)})
        else
            x
        end for x in s
    ]
end

# A getter's result as plain data, so that two can be compared: the package's structs (`CellFont`, …),
# which have no `==`, as their name and fields.
_cvours(T) = (m=parentmodule(T); m === O_CV || parentmodule(m) === O_CV)
function _cvplain(x)
    return if isstructtype(typeof(x)) && _cvours(typeof(x)) && !(x isa AbstractString)
        (nameof(typeof(x)), Tuple(_cvplain(getfield(x, f)) for f in fieldnames(typeof(x))))
    else
        x
    end
end
_cvplain(x::Union{AbstractVector,Tuple,NamedTuple}) = map(_cvplain, x)
_cvplain(x::AbstractDict) = Dict(k => _cvplain(v) for (k, v) in x)

# `src` written in the other form (and back): the getters agree with the file's.
function _other(src, dir; back=false)
    flat = endswith(src, ".fods")
    a = joinpath(dir, splitext(basename(src))[1] * (flat ? ".ods" : ".fods"))
    writeods(a, openods(src; mode="rw"); overwrite=true)
    back || return a
    b = joinpath(dir, splitext(basename(src))[1] * "-back" * (flat ? ".fods" : ".ods"))
    writeods(b, openods(a; mode="rw"); overwrite=true)
    return a, b
end

const _CONV_FIXTURES = vcat(
    [
        joinpath(DATA, f) for f in readdir(DATA) if
        startswith(f, "lo-") && splitext(f)[2] in (".ods", ".fods", ".ots")
    ],
    [
        joinpath(DATA, d, f) for d in (
            "charts",
            "images",
            "links",
            "printing",
            "views",
            "docprops",
            "conditional",
            "validation",
            "dbranges",
            "richtext",
            "lo-options",
            "filters",
            "sort",
            "formula",
        ) for f in readdir(joinpath(DATA, d)) if
        startswith(f, "lo-") && splitext(f)[2] in (".ods", ".fods")
    ],
    [_cv(f) for f in readdir(CONV)],
)

@testset "round trips keep what the getters read" begin
    dir = mktempdir()
    for src in _CONV_FIXTURES
        a, b = _quiet() do
            _other(src, mktempdir(dir); back=true)
        end
        s = _snap(src)
        @test isequal(_snap(a), s)
        @test isequal(_snap(b), s)
    end
end

@testset "our conversion reads as LibreOffice's" begin
    dir = mktempdir()
    for n in ("lo-values", "lo-tables", "lo-scenarios", "lo-named-styles")
        @test isequal(
            _snap(_other(joinpath(DATA, n * ".ods"), dir)),
            _snap(joinpath(DATA, n * ".ods")),
        )
        # LibreOffice's own flat file of it, but for the automatic styles' names, which it makes anew on each
        # save, and the time it was saved
        @test isequal(
            _unnamed(_snap(_other(joinpath(DATA, n * ".ods"), dir))),
            _unnamed(_snap(joinpath(DATA, n * ".fods"))),
        )
    end
    a = _quiet(() -> _other(_cv("lo-features.ods"), dir))
    b = _other(_cv("lo-features.fods"), dir)
    # values, links, pictures and the chart, as LibreOffice's own flat file has them
    for (x, y) in ((a, _cv("lo-features.fods")), (b, _cv("lo-features.ods")))
        X, Y = openods(x), openods(y)
        @test isequal(X[1][:], Y[1][:])
        # (LibreOffice's flat file was made in another folder: its link beside the file says so)
        @test O_CV.getHyperlinks(X[1])[2] == O_CV.getHyperlinks(Y[1])[2]
        @test length(O_CV.getImages(X[1])) == length(O_CV.getImages(Y[1])) == 1
        @test isequal(
            Tables.columntable(O_CV.Charts.getChartData(O_CV.Charts.getCharts(X)[1])),
            Tables.columntable(O_CV.Charts.getChartData(O_CV.Charts.getCharts(Y)[1])),
        )
    end
end

@testset "edits, then the other form" begin
    for src in (joinpath(DATA, "lo-values.ods"), joinpath(DATA, "lo-values.fods"))
        dir = mktempdir()
        edit!(xf) = begin
            ws = xf[1]
            ws["A1"] = "edited"
            ws["H30"] = 42
            O_CV.setFont(ws, "A1:B2"; bold=true, color="FF0000")
            insertRows(ws, 3; count=2)
            addImage(ws, "J2", joinpath(DATA, "images", "red.png"))
            addHyperlink(ws, "J10"; url="report.pdf", display="report")
            ws["S1"] = "k"
            ws["T1"] = "v"
            ws["S2"] = "a"
            ws["T2"] = 1
            ws["S3"] = "b"
            ws["T3"] = 3
            O_CV.Charts.addChart(ws, :column; anchor="L2:Q12", data="S1:T3", title="Edited")
            O_CV.setPageSetup(ws; orientation=:landscape)
            freezePanes(ws; nrows=1)
            O_CV.setDocumentProperties(xf; title="Converted")
            xf
        end
        own = writeods(
            joinpath(dir, "own" * splitext(src)[2]), edit!(openods(src; mode="rw"))
        )
        other = writeods(
            joinpath(dir, "other" * (endswith(src, ".fods") ? ".ods" : ".fods")),
            edit!(openods(src; mode="rw")),
        )
        @test isequal(_snap(other), _snap(own))
        @test O_CV.getHyperlink(openods(other)[1], "J10").url == "report.pdf"
    end
end

@testset "a flat file's own chart, edited, then zipped" begin
    xf = openods(joinpath(DATA, "charts", "lo-charts-flat-cf.fods"); mode="rw")
    c = O_CV.Charts.getCharts(xf)[1]
    O_CV.Charts.setChartTitleText(c, "Changed")
    p = writeods(joinpath(mktempdir(), "c.ods"), xf)
    @test O_CV.Charts.getChartTitle(O_CV.Charts.getCharts(openods(p))[1]) == "Changed"
    @test length(O_CV.Charts.getCharts(openods(p))) == length(O_CV.Charts.getCharts(xf))
end

@testset "relative links point at the same file" begin
    dir = mktempdir()
    xf = openods(joinpath(DATA, "lo-values.ods"); mode="rw")
    addHyperlink(xf[1], "C40"; url="report.pdf")
    f = writeods(joinpath(dir, "l.fods"), xf)
    @test occursin("xlink:href=\"report.pdf\"", read(f, String))
    z = writeods(joinpath(dir, "l2.ods"), openods(f; mode="rw"))
    @test occursin(
        "xlink:href=\"../report.pdf\"",
        String(ZipArchives.zip_readentry(ZipArchives.ZipReader(read(z)), "content.xml")),
    )
    @test O_CV.getHyperlink(openods(f)[1], "C40").url ==
        O_CV.getHyperlink(openods(z)[1], "C40").url ==
        "report.pdf"
    # LibreOffice's own link beside the document, and a web link
    h = _quiet(() -> _other(_cv("hrefs.ods"), dir))
    t = read(h, String)
    @test occursin("xlink:href=\"report.pdf\"", t) &&
        occursin("xlink:href=\"../up.pdf\"", t) &&
        occursin("xlink:href=\"https://example.org/x\"", t) &&
        occursin("xlink:href=\"file:///C:/tmp/abs.pdf\"", t)
    @test occursin("xlink:href=\"linked.png\"", t)          # a linked picture stays linked
    @test occursin("xlink:href=\"..\"", t)                  # an object's own href is the object's
    # a bare relative href, which LibreOffice reads as inside the package (`hrefs.ods/inside.pdf`), is kept
    @test occursin("xlink:href=\"inside.pdf\"", t)
end

@testset "parts in the other form" begin
    dir = mktempdir()
    f = _quiet(() -> _other(_cv("lo-features.ods"), dir))
    t = read(f, String)
    # Basic, the chart, the formula, pictures and replacement pictures inline
    @test occursin("<office:script script:language=\"ooo:Basic\">", t) &&
        occursin("<ooo:module ooo:name=\"Module1\"><ooo:source-code>Sub Hello", t)
    @test occursin("office:mimetype=\"application/vnd.oasis.opendocument.chart\"", t)
    @test occursin("<math xmlns=\"http://www.w3.org/1998/Math/MathML\"", t)
    @test count("<office:binary-data>", t) == 4
    @test !occursin("Pictures/", t) && !occursin("ObjectReplacements", t)
    @test occursin("<style:background-image><office:binary-data>", t)
    # the element order LibreOffice writes
    order = [
        findfirst("<office:$e", t)[1] for e in (
            "meta>",
            "settings>",
            "scripts>",
            "font-face-decls>",
            "styles>",
            "automatic-styles>",
            "master-styles>",
            "body>",
        )
    ]
    @test issorted(order)
    # and back: the same parts as LibreOffice's
    z = writeods(joinpath(dir, "back.ods"), openods(f; mode="rw"))
    r = ZipArchives.ZipReader(read(z))
    names = ZipArchives.zip_names(r)
    @test all(
        in(names),
        [
            "Basic/script-lc.xml",
            "Basic/Standard/script-lb.xml",
            "Basic/Standard/Module1.xml",
            "Object 1/content.xml",
            "Object 1/styles.xml",
            "Object 1/meta.xml",
            "Object 2/content.xml",
            "ObjectReplacements/Object 1",
            "ObjectReplacements/Object 2",
            "styles.xml",
            "meta.xml",
            "settings.xml",
        ],
    )
    @test count(startswith("Pictures/"), names) == 2
    @test occursin(
        "Sub Hello\n  MsgBox &quot;hi&quot;\nEnd Sub\n</script:module>",
        String(ZipArchives.zip_readentry(r, "Basic/Standard/Module1.xml")),
    )
    m = String(ZipArchives.zip_readentry(r, "META-INF/manifest.xml"))
    @test occursin(
        "full-path=\"Object 1/\" manifest:media-type=\"application/vnd.oasis.opendocument.chart\"",
        m,
    )
    @test occursin(
        "full-path=\"Object 2/\" manifest:media-type=\"application/vnd.oasis.opendocument.formula\"",
        m,
    )
    # the background picture is styles.xml's
    @test occursin(
        "<style:background-image xlink:href=\"Pictures/",
        String(ZipArchives.zip_readentry(r, "styles.xml")),
    )
    # an OLE object, both ways
    o = _quiet(() -> _other(_cv("ole.ods"), dir))
    @test occursin(
        r"<draw:object-ole[^>]*><office:binary-data>0M8R4KGxGuE", read(o, String)
    )
    oz = ZipArchives.ZipReader(
        read(writeods(joinpath(dir, "ole-back.ods"), openods(o; mode="rw")))
    )
    k = findfirst(
        n -> !occursin('/', n) && startswith(n, "Object "), ZipArchives.zip_names(oz)
    )
    @test k !== nothing &&
        ZipArchives.zip_readentry(oz, ZipArchives.zip_names(oz)[k])[1:4] ==
          UInt8[0xd0, 0xcf, 0x11, 0xe0]
    @test occursin(
        "application/vnd.sun.star.oleobject",
        String(ZipArchives.zip_readentry(oz, "META-INF/manifest.xml")),
    )
end

@testset "styles and faces of both parts" begin
    dir = mktempdir()
    # a data style named in both parts: styles.xml's is renamed, with what refers to it
    t = read(_other(_cv("collide.ods"), dir), String)
    @test count("style:name=\"N10\"", t) == 1 && count("style:name=\"N10_S1\"", t) == 1
    @test occursin("style:data-style-name=\"N10_S1\"", t)
    @test isequal(_snap(joinpath(dir, "collide.fods")), _snap(_cv("collide.ods")))
    # a face declared in both: styles.xml's, once
    t = read(_other(_cv("faces.ods"), dir), String)
    @test count("<style:font-face style:name=\"Liberation Sans\"", t) == 1 &&
        !occursin("Courier", t)
    # flat to zipped: automatic styles where they are used, faces in both
    z = ZipArchives.ZipReader(read(_other(joinpath(DATA, "lo-values.fods"), dir)))
    st = String(ZipArchives.zip_readentry(z, "styles.xml"))
    ct = String(ZipArchives.zip_readentry(z, "content.xml"))
    @test occursin("<style:page-layout style:name=\"pm1\"", st) &&
        !occursin("<style:page-layout", ct)
    @test occursin("style:name=\"co1\"", ct) && !occursin("style:name=\"co1\"", st)
    @test occursin("<style:font-face style:name=\"Liberation Sans\"", st) &&
        occursin("<style:font-face style:name=\"Liberation Sans\"", ct)
end

@testset "versions and media types" begin
    dir = mktempdir()
    @test occursin(
        "office:version=\"1.2\"", first(read(_other(_cv("v12.ods"), dir), String), 3000)
    )
    f13 = joinpath(dir, "v13.fods")
    write(
        f13,
        replace(
            read(joinpath(DATA, "lo-values.fods"), String),
            "office:version=\"1.4\"" => "office:version=\"1.3\"";
            count=1,
        ),
    )
    z = ZipArchives.ZipReader(read(_other(f13, dir)))
    @test occursin(
        "manifest:version=\"1.3\"",
        String(ZipArchives.zip_readentry(z, "META-INF/manifest.xml")),
    )
    @test all(
        occursin("office:version=\"1.3\"", String(ZipArchives.zip_readentry(z, p))) for
        p in ("content.xml", "styles.xml", "meta.xml", "settings.xml")
    )
    @test readods(joinpath(dir, "v13.ods")).version == "1.3"
    # the media type is the target's: a template saved flat is a document; a flat file saved .ots a template
    t = writeods(
        joinpath(dir, "t.fods"), openods(joinpath(DATA, "lo-scenarios.ots"); mode="rw")
    )
    @test occursin(
        "office:mimetype=\"application/vnd.oasis.opendocument.spreadsheet\"",
        read(t, String),
    )
    o = writeods(
        joinpath(dir, "t.ots"), openods(joinpath(DATA, "lo-values.fods"); mode="rw")
    )
    @test readods(o).container.format === :ots
end

@testset "what the other form can't hold is dropped, with a warning" begin
    dir = mktempdir()
    @test_logs (:warn, r"Configurations2/toolbar/custom_toolbar_exp044.xml") writeods(
        joinpath(dir, "f.fods"), openods(_cv("lo-features.ods"); mode="rw")
    )
    @test_logs (:warn, r"custom/data.xml.*META-INF/documentsignatures.xml") writeods(
        joinpath(dir, "e.fods"), openods(_cv("extra.ods"); mode="rw")
    )
    @test_logs (:warn, r"Dialogs/Standard/Dialog1.xml") match_mode = :any writeods(
        joinpath(dir, "d.fods"), openods(_cv("dialog.ods"); mode="rw")
    )
    # the thumbnail, the manifest, an empty Configurations2/ and what LibreOffice regenerates go without one
    @test_nowarn writeods(
        joinpath(dir, "v.fods"), openods(joinpath(DATA, "lo-values.ods"); mode="rw")
    )
    @test_nowarn writeods(
        joinpath(dir, "c.fods"),
        openods(joinpath(DATA, "charts", "lo-charts-own.ods"); mode="rw"),
    )
    @test_nowarn writeods(
        joinpath(dir, "z.ods"), openods(_cv("lo-features.fods"); mode="rw")
    )
    t = read(joinpath(dir, "d.fods"), String)
    @test !occursin("Dialog1", t) && !occursin("custom_toolbar", t)
    # and a save in the file's own form keeps them all
    k = writeods(joinpath(dir, "d.ods"), openods(_cv("dialog.ods"); mode="rw"))
    @test "Dialogs/Standard/Dialog1.xml" in
        ZipArchives.zip_names(ZipArchives.ZipReader(read(k)))
end

@testset "saving again, and to an IO" begin
    dir = mktempdir()
    xf = openods(joinpath(DATA, "lo-values.ods"); mode="rw")
    xf[1]["A1"] = "one"
    f = writeods(joinpath(dir, "s.fods"), xf)
    xf[1]["A2"] = "two"
    saveods(xf)                                  # to s.fods, converted again
    @test readods(f).container.format === :fods
    @test readods(f)[1]["A1"] == "one" && readods(f)[1]["A2"] == "two"
    io = IOBuffer()
    writeods(io, xf)                             # an IO keeps the form the file was read in
    @test readods(IOBuffer(take!(io))).container.format === :ods
end

@testset "LibreOffice reads the converted files" begin
    if lo_ok(; what="the conversion oracle")
        dir = mktempdir()
        profile = lo_profile_url(joinpath(dir, "lo-profile"))
        files = Pair{String,String}[]
        for src in vcat(
            [
                joinpath(DATA, n) for n in (
                    "lo-values.ods",
                    "lo-values.fods",
                    "lo-tables.ods",
                    "lo-scenarios.fods",
                    "lo-named-styles.ods",
                )
            ],
            [
                joinpath(DATA, "charts", "lo-charts-own.ods"),
                joinpath(DATA, "charts", "lo-charts-flat-cf.fods"),
                joinpath(DATA, "images", "lo-images-own.ods"),
                joinpath(DATA, "images", "lo-images-own.fods"),
                joinpath(DATA, "links", "lo-links-own.fods"),
                _cv("lo-features.ods"),
                _cv("lo-features.fods"),
                _cv("collide.ods"),
            ],
        )
            push!(files, src => _quiet(() -> _other(src, mktempdir(dir))))
        end
        for (src, f) in files                    # one at a time: several have the same name
            # `lo-features` (Basic, a formula, a page background) was made by LibreOffice 26.8. An older one
            # (CI's 26.2) may not load it at all: then its own file of the converted form is tried first,
            # and if that fails too, the version is the cause, not the conversion.
            if startswith(basename(src), "lo-features") &&
                lo_version(SOFFICE) < LO_FIXTURE_VERSION
                own = _cv("lo-features" * splitext(f)[2])
                ok = try
                    lo_convert(
                        own,
                        endswith(own, ".fods") ? "ods" : "fods";
                        outdir=mktempdir(dir),
                        profile,
                    )
                    true
                catch e
                    e isa ErrorException || rethrow()
                    false
                end
                if !ok
                    @info "LibreOffice $(lo_version(SOFFICE)) can't load LibreOffice $(LO_FIXTURE_VERSION)'s own $(basename(own)); its reading of the converted one is not checked"
                    @test_skip false
                    continue
                end
            end
            lo_convert(f, endswith(f, ".fods") ? "ods" : "fods"; outdir=dirname(f), profile)
            l = joinpath(
                dirname(f),
                splitext(basename(f))[1] * (endswith(f, ".fods") ? ".ods" : ".fods"),
            )
            a, b = openods(f), openods(l)
            @test O_CV.sheetnames(a) == O_CV.sheetnames(b)
            @test all(isequal(
                try
                    a[s][:]
                catch
                    nothing
                end,
                try
                    b[s][:]
                catch
                    nothing
                end,
            ) for s in O_CV.sheetnames(a))
            @test sum(length(O_CV.getImages(a[s])) for s in O_CV.sheetnames(a)) ==
                sum(length(O_CV.getImages(b[s])) for s in O_CV.sheetnames(b))
            @test length(O_CV.Charts.getCharts(a)) == length(O_CV.Charts.getCharts(b))
            @test [O_CV.getHyperlinks(a[s]) for s in O_CV.sheetnames(a)] == [O_CV.getHyperlinks(b[s]) for s in O_CV.sheetnames(b)]
            rm(l)
        end
    end
end
