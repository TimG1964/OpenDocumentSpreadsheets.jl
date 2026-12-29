# Container layer: zip/flat detection, media types, manifest, part access, the sheet index,
# and the package writer.

using OpenDocumentSpreadsheets:
    open_container,
    ODFContainer,
    PackagePart,
    write_package,
    package_bytes,
    write_flat,
    read_xml,
    read_bytes,
    partnames,
    haspart,
    odf_version,
    index_sheets,
    parse_manifest,
    readentry_string,
    guess_mediatype,
    MEDIATYPE_ODS,
    MEDIATYPE_OTS,
    NS_MANIFEST
using ZipArchives: ZipArchives
using XML: XML

# DATA (the fixtures folder) is defined in runtests.jl
const SCENARIO_SHEETS = [
    "S01-gaps",
    "S02-identical",
    "S03-col-style",
    "S03b-col-style-cells",
    "S03c-col-style-allrows",
    "S03d-cell-style",
    "S04-row-style",
    "S05-styled-empty",
    "S06-col-widths",
    "S07-row-heights",
    "S08-empty",
    "S09-merge",
    "S10-formula",
    "S11-far",
    "S12-types",
]

const NS_DECL = """xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" xmlns:table="urn:oasis:names:tc:opendocument:xmlns:table:1.0" xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0" """

function content_xml(sheets::Vector{Pair{String,String}}; version="1.4")
    body = join([
        """<table:table table:name="$n"><table:table-row><table:table-cell office:value-type="string"><text:p>$v</text:p></table:table-cell></table:table-row></table:table>"""
        for (n, v) in sheets
    ])
    return """<?xml version="1.0" encoding="UTF-8"?>\n<office:document-content $NS_DECL office:version="$version"><office:automatic-styles/><office:body><office:spreadsheet>$body<table:named-expressions/></office:spreadsheet></office:body></office:document-content>"""
end

# Walk one sheet from its snapshot and collect the text of its first cells, one per row.
function first_cells(entry)
    c = XML.Cursor(entry.node)
    XML.next!(c)
    out = String[]
    XML.for_each_child!(c) do row
        row.nodetype === XML.Element && XML.tag(row) == "table:table-row" || return nothing
        txt = ""
        n = XML.LazyNode(row)
        for cell in XML.children(n)
            XML.nodetype(cell) === XML.Element || continue
            for p in XML.children(cell)
                XML.nodetype(p) === XML.Element && (txt = if XML.simple_value(p) === nothing
                    ""
                else
                    String(XML.simple_value(p))
                end)
            end
            break
        end
        push!(out, txt)
        return XML.skip_element!(row)
    end
    return out
end

@testset "writer: zip layout" begin
    parts = [PackagePart("content.xml", content_xml(["A" => "x"]))]
    b = package_bytes(parts)
    le16(i) = Int(b[i + 1]) | Int(b[i + 2]) << 8
    @test b[1:4] == UInt8[0x50, 0x4b, 0x03, 0x04]
    @test le16(8) == 0                       # stored
    @test le16(28) == 0                      # no extra field
    @test String(b[31:38]) == "mimetype"
    @test String(b[39:(38 + length(MEDIATYPE_ODS))]) == MEDIATYPE_ODS
    zr = ZipArchives.ZipReader(b)
    @test ZipArchives.zip_names(zr) == ["mimetype", "content.xml", "META-INF/manifest.xml"]
    m = parse_manifest(readentry_string(zr, "META-INF/manifest.xml"))
    @test m[1].path == "/" && m[1].mediatype == MEDIATYPE_ODS && m[1].version == "1.4"
    @test m[2].path == "content.xml" && m[2].mediatype == "text/xml"
end

@testset "writer: versions, media types and argument checks" begin
    c = [PackagePart("content.xml", content_xml(["A" => "x"]; version="1.3"))]
    zr = ZipArchives.ZipReader(package_bytes(c; version="1.3"))
    @test parse_manifest(readentry_string(zr, "META-INF/manifest.xml"))[1].version == "1.3"
    @test_throws ArgumentError package_bytes(c; version="1.2")
    @test_throws ArgumentError package_bytes(
        c; mediatype="application/vnd.oasis.opendocument.text"
    )
    @test_throws ArgumentError package_bytes([PackagePart("styles.xml", "<x/>")])           # no content.xml
    @test_throws ArgumentError package_bytes([c[1], PackagePart("mimetype", "x")])
    @test_throws ArgumentError package_bytes([
        c[1], PackagePart("META-INF/manifest.xml", "x")
    ])
    @test_throws ArgumentError package_bytes([c[1], c[1]])
    @test_throws ArgumentError package_bytes([c[1], PackagePart("/abs.xml", "x")])
    ots = open_container(package_bytes(c; mediatype=MEDIATYPE_OTS))
    @test ots.format === :ots
    @test guess_mediatype("Pictures/a.PNG") == "image/png"
    @test guess_mediatype("x.bin") == "application/octet-stream"
    @test PackagePart("Pictures/a.png", UInt8[1, 2, 3]).compress == false
    @test PackagePart("content.xml", "x").compress == true
end

@testset "writer: destinations" begin
    parts = [
        PackagePart("content.xml", content_xml(["A" => "x"])),
        PackagePart("Pictures/p.png", UInt8[0x89, 0x50, 0x4e, 0x47]),
    ]
    mktempdir() do dir
        p = joinpath(dir, "t.ods")
        @test write_package(p, parts) == p
        c = open_container(p)
        @test c.format === :ods
        @test read_bytes(c, "Pictures/p.png") == UInt8[0x89, 0x50, 0x4e, 0x47]
        @test any(e -> e.path == "Pictures/p.png" && e.mediatype == "image/png", c.manifest)
        # writing again replaces the file
        write_package(p, [parts[1]])
        @test !haspart(open_container(p), "Pictures/p.png")
    end
    # an IO that already holds data: the package is built in memory and appended as is
    io = IOBuffer()
    write(io, "PREFIX")
    write_package(io, parts)
    @test isopen(io)
    b = take!(io)
    @test String(b[1:6]) == "PREFIX"
    @test open_container(b[7:end]).format === :ods
    # a non-seekable stream
    bs = Base.BufferStream()
    write_package(bs, parts)
    close(bs)
    @test open_container(read(bs)).format === :ods
end

@testset "reader: LibreOffice fixtures" begin
    for (file, fmt) in [
        ("lo-scenarios.ods", :ods), ("lo-scenarios.fods", :fods), ("lo-scenarios.ots", :ots)
    ]
        c = open_container(joinpath(DATA, file))
        @test c.format === fmt
        xml = read_xml(c, :content)
        @test odf_version(xml) == "1.4"
        sheets = index_sheets(xml)
        @test [s.name for s in sheets] == SCENARIO_SHEETS
        @test [s.index for s in sheets] == 1:length(SCENARIO_SHEETS)
        # S01-gaps: rows 1, 2-4 (repeated), 5, 6-9 (repeated), 10
        s01 = sheets[1]
        cnt = Ref(0)
        cur = XML.Cursor(s01.node)
        XML.next!(cur)
        @test XML.tag(cur) == "table:table"
        XML.for_each_child!(cur) do ch
            ch.nodetype === XML.Element && XML.tag(ch) == "table:table-row" && (cnt[] += 1)
            ch.nodetype === XML.Element && XML.skip_element!(ch)
        end
        @test cnt[] == 5
        if fmt === :fods
            @test read_xml(c, :styles) === xml          # one document holds every part
            @test partnames(c) == ["content.xml"]
            @test_throws ArgumentError read_bytes(c, "content.xml")
        else
            @test read_xml(c, :styles) isa String
            @test read_xml(c, :meta) isa String
            @test any(e -> e.path == "/" && e.version == "1.4", c.manifest)
        end
    end
    @test_throws ArgumentError read_xml(
        open_container(joinpath(DATA, "lo-scenarios.ods")), :bogus
    )
end

@testset "round trip through our writer" begin
    xml = content_xml(["First" => "a", "Second" => "b", "Third & last" => "c"])
    xml = replace(xml, "Third & last" => "Third &amp; last")
    c = open_container(package_bytes([PackagePart("content.xml", xml)]))
    s = index_sheets(read_xml(c, :content))
    @test [x.name for x in s] == ["First", "Second", "Third & last"]
    @test first_cells(s[2]) == ["b"]
    @test first_cells(s[3]) == ["c"]
end

@testset "reader: tolerance and errors" begin
    xml = content_xml(["A" => "x"])
    # no mimetype entry, but a manifest root entry (LibreOffice opens these)
    buf = IOBuffer()
    ZipArchives.ZipWriter(buf) do w
        ZipArchives.zip_writefile(w, "content.xml", codeunits(xml))
        ZipArchives.zip_writefile(
            w,
            "META-INF/manifest.xml",
            codeunits(
                OpenDocumentSpreadsheets.manifest_xml(
                    [PackagePart("content.xml", xml)], MEDIATYPE_ODS, "1.4"
                ),
            ),
        )
    end
    @test open_container(take!(buf)).format === :ods
    # neither mimetype nor manifest
    buf = IOBuffer()
    ZipArchives.ZipWriter(
        w -> ZipArchives.zip_writefile(w, "content.xml", codeunits(xml)), buf
    )
    @test_throws ArgumentError open_container(take!(buf))
    # a different ODF document type
    buf = IOBuffer()
    ZipArchives.ZipWriter(buf) do w
        ZipArchives.zip_writefile(
            w, "mimetype", codeunits("application/vnd.oasis.opendocument.text")
        )
        ZipArchives.zip_writefile(w, "content.xml", codeunits(xml))
    end
    @test_throws ArgumentError open_container(take!(buf))
    # not a package at all
    @test_throws ArgumentError open_container(UInt8[1, 2, 3, 4, 5])
    @test_throws ArgumentError open_container(Vector{UInt8}("<html/>"))
    # a flat document of another type
    @test_throws ArgumentError open_container(
        Vector{UInt8}(
            """<office:document $NS_DECL office:mimetype="application/vnd.oasis.opendocument.text"/>""",
        ),
    )
    # a damaged part (stored, so a flipped byte reaches the CRC check)
    b = package_bytes([PackagePart("content.xml", xml; compress=false)])
    i = findfirst(codeunits("office:spreadsheet"), b)
    b[first(i)] = UInt8('O')
    @test_throws ArgumentError read_xml(open_container(b), :content)
    # encrypted with a password, by ODF 1.2 encryption and by LibreOffice 24.2+ (the whole package)
    for f in ("lo-encrypted-odf12.ods", "lo-encrypted-wholesome.ods")
        p = joinpath(DATA, "encrypted", f)
        @test_throws ArgumentError open_container(p)
        e = try
            readods(p)
            nothing
        catch err
            err
        end
        @test e isa OpenDocumentSpreadsheets.ODSError
        msg = sprint(showerror, e)
        @test occursin("encrypted with a password", msg) &&
            occursin("ODSDecrypt", msg) &&
            occursin(f, msg)
    end
end

@testset "reader: flat document with BOM and CRLF line ends" begin
    flat =
        "\ufeff<?xml version=\"1.0\" encoding=\"UTF-8\"?>\r\n<office:document $NS_DECL office:version=\"1.3\" office:mimetype=\"$MEDIATYPE_ODS\">\r\n<office:body>\r\n<office:spreadsheet>\r\n" *
        "<table:table table:name=\"One\">\r\n<table:table-row><table:table-cell office:value-type=\"string\"><text:p>r1</text:p></table:table-cell></table:table-row>\r\n</table:table>\r\n" *
        "<table:table table:name=\"Two\">\r\n<table:table-row><table:table-cell office:value-type=\"string\"><text:p>r2</text:p></table:table-cell></table:table-row>\r\n</table:table>\r\n" *
        "</office:spreadsheet>\r\n</office:body>\r\n</office:document>\r\n"
    c = open_container(Vector{UInt8}(flat))
    @test c.format === :fods
    xml = read_xml(c, :content)
    @test odf_version(xml) == "1.3"
    s = index_sheets(xml)
    @test [x.name for x in s] == ["One", "Two"]
    @test first_cells(s[2]) == ["r2"]
    mktempdir() do dir
        p = joinpath(dir, "f.fods")
        write_flat(p, flat)
        @test [x.name for x in index_sheets(read_xml(open_container(p), :content))] == ["One", "Two"]
    end
end

# LibreOffice as the oracle: `SOFFICE`, from runtests.jl.

@testset "LibreOffice opens what we write" begin
    if lo_ok(; what="the oracle round trip")
        mktempdir() do dir
            xml = replace(
                content_xml(["Data" => "hello"]),
                "<text:p>hello</text:p>" => "<text:p>hello</text:p>",
            )
            for (v, fmt, mt) in [
                ("1.4", "ods", MEDIATYPE_ODS),
                ("1.3", "ods", MEDIATYPE_ODS),
                ("1.4", "ots", MEDIATYPE_OTS),
            ]
                p = joinpath(dir, "w$(replace(v, "." => ""))." * fmt)
                write_package(
                    p,
                    [
                        PackagePart(
                            "content.xml",
                            replace(
                                xml, "office:version=\"1.4\"" => "office:version=\"$v\""
                            ),
                        ),
                    ];
                    mediatype=mt,
                    version=v,
                )
                profile = lo_profile_url(joinpath(dir, "lo-profile"))
                outdir = joinpath(dir, "csv")
                lo_convert(p, "csv"; outdir=outdir, profile=profile)
                csv = joinpath(outdir, splitext(basename(p))[1] * ".csv")
                @test isfile(csv) && strip(read(csv, String)) == "hello"
            end
        end
    end
end

# A file another program wrote: ODF 1.2, content.xml and the manifest only (no styles, meta or
# settings). An edit keeps its version, and the manifest says the same, since LibreOffice refuses
# a package whose two versions differ.
@testset "an edited ODF 1.2 file from another program" begin
    content = """<?xml version="1.0" encoding="UTF-8"?>
    <office:document-content xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" xmlns:table="urn:oasis:names:tc:opendocument:xmlns:table:1.0" xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0" xmlns:of="urn:oasis:names:tc:opendocument:xmlns:of:1.2" office:version="1.2"><office:body><office:spreadsheet><table:table table:name="Data"><table:table-row><table:table-cell office:value-type="string"><text:p>Name</text:p></table:table-cell><table:table-cell office:value-type="string"><text:p>Qty</text:p></table:table-cell></table:table-row><table:table-row><table:table-cell office:value-type="string"><text:p>apples</text:p></table:table-cell><table:table-cell table:formula="of:=1+2" office:value-type="float" office:value="3"><text:p>3</text:p></table:table-cell></table:table-row></table:table></office:spreadsheet></office:body></office:document-content>"""
    manifest = """<?xml version="1.0" encoding="UTF-8"?>
    <manifest:manifest xmlns:manifest="urn:oasis:names:tc:opendocument:xmlns:manifest:1.0" manifest:version="1.2"><manifest:file-entry manifest:full-path="/" manifest:media-type="application/vnd.oasis.opendocument.spreadsheet"/><manifest:file-entry manifest:full-path="content.xml" manifest:media-type="text/xml"/></manifest:manifest>"""
    edits = [
        "value" => xf -> (xf["Data"]["A3"] = "pears"),
        "font" => xf -> setFont(xf["Data"], "A1:B1"; bold=true),
        "width" => xf -> setColumnWidth(xf["Data"], "A"; width=15),
        "sheet" => xf -> addsheet!(xf, "More"),
    ]
    mktempdir() do dir
        paths = String[]
        for (name, edit) in edits
            p = joinpath(dir, "other-$name.ods")
            ZipArchives.ZipWriter(p) do w
                ZipArchives.zip_writefile(w, "mimetype", codeunits(MEDIATYPE_ODS))
                ZipArchives.zip_writefile(w, "META-INF/manifest.xml", codeunits(manifest))
                ZipArchives.zip_writefile(w, "content.xml", codeunits(content))
            end
            @test readods(p)["Data"]["A1:B2"] == Any["Name" "Qty"; "apples" 3]
            openods(edit, p; mode="rw")
            zr = ZipArchives.ZipReader(read(p))
            @test odf_version(String(ZipArchives.zip_readentry(zr, "content.xml"))) == "1.2"
            m = String(ZipArchives.zip_readentry(zr, "META-INF/manifest.xml"))
            @test occursin(
                "<manifest:manifest xmlns:manifest=\"$NS_MANIFEST\" manifest:version=\"1.2\"",
                m,
            )
            @test occursin("manifest:full-path=\"/\" manifest:version=\"1.2\"", m)
            push!(paths, p)
        end
        if lo_ok(; what="the edited ODF 1.2 oracle")
            out = joinpath(dir, "lo")
            lo_convert(
                paths,
                "fods";
                outdir=out,
                profile=lo_profile_url(joinpath(dir, "lo-profile")),
            )
            for (p, (name, _)) in zip(paths, edits)
                f = joinpath(out, splitext(basename(p))[1] * ".fods")
                @test isfile(f)                                   # LibreOffice opened it
                isfile(f) || continue
                lo = readods(f)
                @test lo["Data"]["A2"] == "apples"
                name == "value" && @test lo["Data"]["A3"] == "pears"
                name == "font" && @test haskey(
                    OpenDocumentSpreadsheets.getFont(lo["Data"], "A1").font, "b"
                )
                name == "width" &&
                    @test OpenDocumentSpreadsheets.getColumnWidth(lo["Data"], "A1") ≈ 15 atol =
                        1
                name == "sheet" && @test sheetnames(lo) == ["Data", "More"]
            end
        end
    end
end

# Parts are made as they are written, so a failure part-way used to leave the target truncated:
# saving back to the file that was read lost it. The file is now written beside the target and
# moved into place when finished.
@testset "a failed save leaves the file as it was" begin
    dir = mktempdir()
    boom = io -> (write(io, "<office:document-content"); error("boom"))
    xf = newods()
    xf[1]["A1"] = 1
    p = writeods(joinpath(dir, "keep.ods"), xf)
    before = read(p)
    @test_throws ErrorException write_package(p, [PackagePart("content.xml", boom)])
    @test read(p) == before
    pf = writeods(joinpath(dir, "keep.fods"), xf)
    flat = read(pf)
    @test_throws ErrorException write_flat(pf, boom)
    @test read(pf) == flat
    @test_throws ErrorException streamods(
        s -> (addsheet!(s, "S"); error("boom")), p; overwrite=true
    )
    @test read(p) == before
    @test_throws ErrorException streamods(s -> error("boom"), joinpath(dir, "new.ods"))
    @test sort(readdir(dir)) == ["keep.fods", "keep.ods"]            # no temporary file is left
    # an edit saved back over its own file, through a link where links can be made
    rw = openods(p; mode="rw")
    rw[1]["A2"] = 2
    @test saveods(rw) == abspath(p) && readods(p)[1]["A2"] == 2
    link = joinpath(dir, "link.ods")
    made = try
        symlink(p, link)
        true
    catch e
        e isa Base.IOError || rethrow()
        false
    end
    if made
        rl = openods(link; mode="rw")
        rl[1]["A3"] = 3
        saveods(rl)
        @test islink(link) && readods(p)[1]["A3"] == 3
    end
end

@testset "a zip directory's size is not allocated up front" begin
    # a 17-byte part whose zip directory claims 2 GB: an error, not a 2 GB allocation first
    io = IOBuffer()
    ZipArchives.ZipWriter(io) do w
        ZipArchives.zip_newfile(w, "a.xml"; compress=true)
        write(w, "hello hello hello")
        ZipArchives.zip_commitfile(w)
    end
    b = take!(io)
    cd = findfirst(b"PK\x01\x02", b)[1]
    for at in (1 + 22, cd + 24)               # the local header's and the central directory's uncompressed size
        b[at:(at + 3)] .= reinterpret(UInt8, [htol(UInt32(0x7fff0000))])
    end
    zr = ZipArchives.ZipReader(b)
    SC = OpenDocumentSpreadsheets.SheetCore
    for read in (
        () -> SC.readentry_string(zr, "a.xml"),
        () -> SC.readentry_prefix((d, n) -> nothing, zr, "a.xml"),
    )
        read_err() =
            try
                read()
                nothing
            catch e
                e
            end
        read_err()                                            # compiled
        @test (@allocated read_err()) < 50_000_000
        @test occursin("shorter than the zip directory says", sprint(showerror, read_err()))
    end
end

# An `IO` that fails once it has been given `limit` bytes, or takes its time
mutable struct _TestSink <: IO
    data::IOBuffer
    limit::Int
    delay::Float64
end
function Base.unsafe_write(s::_TestSink, p::Ptr{UInt8}, n::UInt)
    s.delay > 0 && sleep(s.delay)
    position(s.data) + n > s.limit && throw(Base.IOError("disk full", 28))
    return unsafe_write(s.data, p, n)
end

@testset "writing from a task" begin
    O = OpenDocumentSpreadsheets
    threads = Threads.nthreads(:default) + Threads.nthreads(:interactive)
    sink(limit=typemax(Int), delay=0.0) = _TestSink(IOBuffer(), limit, delay)
    # small and large writes, in order, to a slow destination: never more than the buffers allowed
    s = sink(typemax(Int), 0.01)
    expected = IOBuffer()
    used = Ref{Any}(nothing)
    big = rand(UInt8, 3 * O._BUFFER_SIZE + 123)
    O._with_task(s) do t
        used[] = t
        O._write_chunked(t) do io
            for i in 1:400_000
                print(io, "line ", i, '\n')
                i == 200_000 && write(io, big)
            end
            return nothing
        end
    end
    for i in 1:400_000
        print(expected, "line ", i, '\n')
        i == 200_000 && write(expected, big)
    end
    @test take!(s.data) == take!(expected)
    @test (used[].task !== nothing) == (threads > 1)
    @test used[].made <= O._MAX_BUFFERS
    @test used[].task === nothing || istaskdone(used[].task)
    # a small part starts no task
    s = sink()
    O._with_task(s) do t
        used[] = t
        O._write_chunked(io -> print(io, "small"), t)
        return write(t, 0x21)
    end
    @test String(take!(s.data)) == "small!" && used[].task === nothing
    # an error of the destination's is raised as it is: while writing (the caller is stopped long before
    # it has written everything), and when only the end of the part meets it
    written = Ref(0)
    @test_throws Base.IOError O._with_task(sink(2 * O._BUFFER_SIZE)) do t
        used[] = t
        return O._write_chunked(t) do io
            for _ in 1:200
                write(io, zeros(UInt8, O._BUFFER_SIZE ÷ 2))
                written[] += 1
            end
            return nothing
        end
    end
    @test written[] < 50
    @test used[].task === nothing || istaskdone(used[].task)
    @test_throws Base.IOError O._with_task(sink(O._BUFFER_SIZE, 0.05)) do t
        return write(t, zeros(UInt8, O._BUFFER_SIZE + 1))
    end
    # the caller's own error, with the task running
    @test_throws ErrorException O._with_task(sink(typemax(Int), 0.05)) do t
        used[] = t
        write(t, zeros(UInt8, 3 * O._BUFFER_SIZE))
        return error("boom")
    end
    @test used[].task === nothing || istaskdone(used[].task)
end

@testset "a large write that fails leaves the file as it was" begin
    dir = mktempdir()
    p = writetable(joinpath(dir, "keep.ods"), (a=[1, 2],))
    before = read(p)
    # rows enough for several buffers, then a failure: streamed, and in a part made as it is written
    @test_throws ErrorException streamods(p; overwrite=true) do s
        sh = addsheet!(s, "S")
        for i in 1:60_000
            writerow!(sh, (i, "text $i", i / 3))
        end
        return error("boom")
    end
    @test_throws ErrorException write_package(
        p, [PackagePart("content.xml", function (io)
            for i in 1:500_000
                print(io, "<a>", i, "</a>")
            end
            return error("boom")
        end)]
    )
    @test read(p) == before && readdir(dir) == ["keep.ods"]
    # and one that doesn't: every row, across the buffers' edges
    streamods(p; overwrite=true) do s
        sh = addsheet!(s, "S"; columns=["n", "t"])
        foreach(i -> writerow!(sh, (i, "text $i")), 1:60_000)
        return nothing
    end
    @test readtable(p, 1).data == [collect(1:60_000), ["text $i" for i in 1:60_000]]
end
