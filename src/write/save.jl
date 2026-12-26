# Saving: `writeods`, `saveods`, and the parts of a new document.
#
# Adapted from XLSX.jl 0.13.4 (src/save.jl `writexlsx`, `savexlsx`, `_reset_io_for_save!`,
# `_check_overwrite`), MIT License, Copyright (c) 2018-2026 Felipe Noronha Tavares and other
# contributors. A file that was read is saved by patching its parts; a new one is
# written whole, in ODF 1.4 by default.

const _STYLES_BODY = """<office:styles><style:default-style style:family="table-cell"/><style:style style:name="Default" style:family="table-cell"/></office:styles>"""

_generator() = "OpenDocumentSpreadsheets.jl/$(pkgversion(@__MODULE__))"

function _meta_body()
    now = Dates.format(Dates.now(Dates.UTC), "yyyy-mm-ddTHH:MM:SS")
    return "<office:meta><meta:generator>$(_generator())</meta:generator><meta:creation-date>$now</meta:creation-date></office:meta>"
end
# A new file's office:meta, with the document properties set
_meta_body(::Nothing) = _meta_body()
_meta_body(xf::ODSFile) = xf.meta === nothing ? _meta_body() : _meta_element(xf)

function _write_body(io::IO, xf::ODSFile; display::Bool=true)
    print(io, "<office:body><office:spreadsheet", _wb_protection_attrs_xml(xf), ">")   # structure protection
    print(io, _rules_xml(xf))                        # validations
    foreach(ws -> write_table(io, ws; display), xf.sheets)
    isempty(xf.persons.added) ||
        print(io, "<loext:persons>", _persons_xml(xf.persons.added), "</loext:persons>")   # threads' people
    isempty(xf.names) || print(
        io,
        "<table:named-expressions>",
        _names_xml(xf.names),
        "</table:named-expressions>",
    )
    dbx = _db_model_xml(xf)                          # tables, after the names
    isempty(dbx) || print(io, "<table:database-ranges>", dbx, "</table:database-ranges>")
    print(io, "</office:spreadsheet></office:body>")
    return nothing
end

const _XMLDECL = """<?xml version="1.0" encoding="UTF-8"?>\n"""

# The font faces OpenDocumentSpreadsheets declared, and the namespaces content.xml needs:
# svg for them and for notes' sizes, loext for LibreOffice's extensions and threads.
function _faces(xf::ODSFile)
    fx = added_faces_xml(xf.styles)
    ns = _xmlns(p for p in _content_ns(xf) if p != "xlink")   # a new part declares xlink (`_NS_DECL`)
    return (ns, isempty(fx) ? "" : "<office:font-face-decls>$fx</office:font-face-decls>")
end

# The namespaces content.xml needs besides the base ones, for what was added to it: one rule for a
# new file and a patched one. svg: font faces, notes' sizes, pictures; loext: LibreOffice's
# extensions, threads and formulas that spill; xlink and draw: pictures and links;
# calcext: tables' totals rows, conditional formats, sparklines.
function _content_ns(xf::ODSFile)
    need = String[]
    (!isempty(added_faces_xml(xf.styles)) || _has_notes(xf) || _has_frames(xf)) &&
        push!(need, "svg")
    (
        _needs_loext(xf.styles) ||
        _needs_protection_loext(xf) ||
        _has_threads(xf) ||
        _has_spills(xf)
    ) && push!(need, "loext")
    (_needs_xlink(xf.styles) || _has_frames(xf)) && push!(need, "xlink")
    _has_frames(xf) && push!(need, "draw")
    (_has_footers(xf) || _has_cfs(xf) || _has_sparks(xf)) && push!(need, "calcext")
    return need
end

# The namespaces styles.xml needs besides the base ones: svg for the font faces it declares
# (`faces`, their XML), loext for LibreOffice's extensions.
function _styles_ns(styles::StyleIndex, faces::AbstractString)
    return String[
        p for (p, yes) in (("svg", !isempty(faces)), ("loext", _needs_loext(styles))) if yes
    ]
end

# A new file's content.xml, written to `io` as it is made. The styles come first:
# writing the sheets adds none (styles are added when cells are set or formatted).
function write_new_content(io::IO, xf::ODSFile, version; display::Bool=true)
    svg, faces = _faces(xf)
    print(
        io,
        _XMLDECL,
        "<office:document-content",
        _NS_DECL,
        svg,
        " office:version=\"",
        version,
        "\">",
        faces,
        "<office:automatic-styles>",
        added_styles_xml(xf.styles, used_styles(xf)),
        _table_styles_xml(xf),
        "</office:automatic-styles>",
    )
    _write_body(io, xf; display)
    print(io, "</office:document-content>")
    return nothing
end

# (`named`: more named styles for office:styles, as a streamed file's column formats
# or the named styles OpenDocumentSpreadsheets added; `ns`: namespace declarations they need; `faces`:
# the font faces they name)
function new_styles_xml(
    version,
    named::AbstractString="",
    ns::AbstractString="",
    faces::AbstractString="";
    autos::AbstractString="",
    masters::AbstractString="",
)
    return string(
        _XMLDECL,
        "<office:document-styles",
        _NS_DECL,
        ns,
        " office:version=\"",
        version,
        "\">",
        isempty(faces) ? "" : "<office:font-face-decls>$faces</office:font-face-decls>",
        replace(_STYLES_BODY, "</office:styles>" => named * "</office:styles>"),
        if isempty(autos)
            "<office:automatic-styles/>"
        else
            "<office:automatic-styles>" * autos * "</office:automatic-styles>"
        end,
        if isempty(masters)
            "<office:master-styles/>"
        else
            "<office:master-styles>" * masters * "</office:master-styles>"
        end,
        "</office:document-styles>",
    )
end

"""
    used_styles(ods) -> Union{UsedStyles, Nothing}

The cell, column and row styles the loaded sheets refer to, so that only the added styles in
use are written. `nothing` when OpenDocumentSpreadsheets added none: then nothing is scanned. A
sheet that was never loaded can't refer to an added style; its text is copied as it is.
"""
function used_styles(xf::ODSFile)
    sh = xf.styles.sheet[1]
    (sh === nothing || (isempty(sh.added) && all(ls -> isempty(ls.added), sh.lines))) &&
        return nothing
    u = UsedStyles()
    for ws in _sheets(xf)
        s = ws.store
        if s !== nothing
            for r in s.rows, run in r.runs
                push!(u.ids, run.data.style)
            end
            for c in s.cols
                c.default_style >= 0 && push!(u.ids, c.default_style)
            end
        end
        f = ws.formats
        f === nothing && continue
        for r in f.cells, run in r.runs
            run.data.style >= 0 && push!(u.ids, run.data.style)
        end
        for c in f.cols
            c.default >= 0 && push!(u.ids, c.default)
            push!(u.cols, c.style)
        end
        for r in f.rows
            r.default >= 0 && push!(u.ids, r.default)
            push!(u.rows, r.style)
        end
    end
    return u
end

# A new file's styles.xml, with the named styles OpenDocumentSpreadsheets added.
function _new_styles(xf::ODSFile, version)
    fx = faces_xml(_named_faces(xf.styles))
    ns = _xmlns(_styles_ns(xf.styles, fx))
    autos, masters = _page_styles_xml(xf)                     # page styles
    return new_styles_xml(version, named_styles_xml(xf.styles), ns, fx; autos, masters)
end

new_meta_xml(version) = new_meta_xml(nothing, version)
function new_meta_xml(xf, version)
    return string(
        _XMLDECL,
        "<office:document-meta",
        _NS_DECL,
        " office:version=\"",
        version,
        "\">",
        _meta_body(xf),
        "</office:document-meta>",
    )
end

function write_new_flat(io::IO, xf::ODSFile, version, mediatype; display::Bool=true)
    svg, faces = _faces(xf)
    # view settings: office:settings after the meta, with the namespaces LibreOffice needs to read them
    vs = _views_edited(xf) ? _settings_views(xf, "<office:settings></office:settings>") : ""
    vns = isempty(vs) ? "" : _xmlns(("config", "ooo"))
    print(
        io,
        _XMLDECL,
        "<office:document",
        _NS_DECL,
        svg,
        vns,
        " office:version=\"",
        version,
        "\" office:mimetype=\"",
        mediatype,
        "\">",
        _meta_body(xf),
        vs,
        faces,
        replace(
            _STYLES_BODY,
            "</office:styles>" => named_styles_xml(xf.styles) * "</office:styles>",
        ),
        "<office:automatic-styles>",
        added_styles_xml(xf.styles, used_styles(xf)),
        _table_styles_xml(xf),
        first(_page_styles_xml(xf)),
        "</office:automatic-styles>",
    )
    pm = last(_page_styles_xml(xf))                            # master pages
    isempty(pm) || print(io, "<office:master-styles>", pm, "</office:master-styles>")
    _write_body(io, xf; display)
    print(io, "</office:document>")
    return nothing
end

# :ods, :ots or :fods, for a destination.
function _output_format(dest, xf::ODSFile)
    if dest isa AbstractString
        ext = lowercase(splitext(dest)[2])
        ext == ".fods" && return :fods
        ext == ".ots" && return :ots
        ext == ".ods" && return :ods
    end
    return isnewfile(xf) ? :ods : xf.container.format
end

_mediatype(fmt::Symbol) = fmt === :ots ? MEDIATYPE_OTS : MEDIATYPE_ODS

function _check_overwrite(dest, overwrite::Bool)
    return dest isa AbstractString &&
           !overwrite &&
           isfile(dest) &&
           throw(ODSError("$dest already exists. Use `overwrite=true` to replace it."))
end

# An embedded object's content (a chart: `Object 1/content.xml`) with its references replayed
# through the structural edits; the original bytes when none changes.
function _rewritten_part(xf::ODSFile, bytes::Vector{UInt8})
    s = _ns_canonical(String(copy(bytes)))        # the rewriter matches names as written
    out = IOBuffer()
    rewrite_xml(out, RefRewriter(xf.ops, s), s, 1, ncodeunits(s))
    new = take!(out)
    return new == bytes ? bytes : new
end

# A part's data in a patched save: content.xml written as it is made, styles.xml with the named
# styles, settings.xml after sheet operations, embedded objects with their references replayed,
# everything else as it was. A part that is patched is patched from its text with the
# usual namespace prefixes; one that isn't keeps its bytes, whatever its prefixes.
function _patched_part_data(xf::ODSFile, name::String, content)
    cont = xf.container
    name == "content.xml" && return content
    name == "styles.xml" &&
        (has_named_styles(xf.styles) || _pages_edited(xf)) &&
        return patched_styles(xf, read_part_text(cont, name))
    if name == "settings.xml" && _settings_edited(xf)
        b = read_bytes(cont, name)
        s = patched_settings(xf, _ns_canonical(String(copy(b))))
        return codeunits(s) == b ? b : s
    end
    name == "meta.xml" &&
        _meta_edited(xf) &&
        return _patched_meta(xf, read_part_text(cont, name))
    if endswith(name, "/content.xml")
        o = name[1:(end - ncodeunits("/content.xml"))]
        haskey(xf.chartobjs, o) && return _chart_text_now(xf, o)      # a file's chart, edited
        isempty(xf.ops) || return _rewritten_part(xf, read_bytes(cont, name))
    end
    if endswith(name, "/styles.xml")             # a file's chart, edited: its dashes
        o = get(xf.chartobjs, name[1:(end - ncodeunits("/styles.xml"))], nothing)
        o === nothing || isempty(o.styles) || return o.styles
    end
    return read_bytes(cont, name)
end

# The parts of a zipped file that was read, with content.xml patched.
function _patched_parts(xf::ODSFile; display::Bool=true)
    cont = xf.container
    mts = Dict(e.path => e.mediatype for e in cont.manifest)
    # Embedded objects (charts) whose frames may be gone, with their sheet, cells or copy:
    # content.xml is written first, and the objects its frames still embed are noted as it goes, so
    # that only those objects are written and listed. Without structural
    # operations every frame stays, and nothing changes.
    objs = _object_dirs(cont)
    gating =
        (!isempty(xf.ops) && (!isempty(objs) || !isempty(xf.objcopies))) ||
        !isempty(xf.chartobjs) ||
        _charts_removed(xf)
    seen = Set{String}()
    content = if gating
        (io -> _write_chunked(o -> write_patched_content(o, xf; display), _HrefScan(io, seen)))
    else
        (io -> write_patched_content(io, xf; display))     # written into the zip as it is made
    end     # written into the zip as it is made
    objof(name) = (
        i=findfirst('/', name);
        top=i === nothing ? "" : name[1:prevind(name, i)];
        if top == "ObjectReplacements"
            name[(i + 1):end]
        elseif top in objs
            top
        else
            nothing
        end
    )
    keepif(o) = gating && o !== nothing ? (() -> o in seen) : nothing
    # a part's media type as the manifest lists it (an object's picture: ""), else guessed
    mediatype(name) =
        if haskey(mts, name) &&
            (!isempty(mts[name]) || startswith(name, "ObjectReplacements/"))
            mts[name]
        else
            guess_mediatype(name)
        end
    parts = PackagePart[]
    for name in partnames(cont)
        name in _RESERVED_PARTS && continue
        if endswith(name, "/")                   # a directory entry: kept, as an empty folder
            push!(
                parts,
                PackagePart(
                    name,
                    UInt8[];
                    mediatype=get(mts, name, ""),
                    compress=false,
                    keep=keepif(objof(name[1:prevind(name, end)] * "/x")),
                ),
            )
            continue
        end
        data = _patched_part_data(xf, name, content)
        push!(
            parts,
            PackagePart(name, data; mediatype=mediatype(name), keep=keepif(objof(name))),
        )
    end
    # content.xml first when it decides which objects are written
    gating && (
        parts = vcat(
            filter(p -> p.name == "content.xml", parts),
            filter(p -> p.name != "content.xml", parts),
        )
    )
    # directories the manifest lists with a media type but the zip has no entry for: an embedded
    # chart's `Object 1/` (without it LibreOffice loads the chart without its data)
    names = Set(partnames(cont))
    for e in cont.manifest
        (
            endswith(e.path, "/") &&
            e.path != "/" &&
            !isempty(e.mediatype) &&
            !(e.path in names)
        ) || continue
        o = e.path[1:prevind(e.path, end)]
        push!(
            parts, manifest_entry(e.path, e.mediatype; keep=keepif(o in objs ? o : nothing))
        )
    end
    # embedded objects that sheet copies duplicated: their parts under the new name, made
    # from the file's own object (a copy of a copy, from the first one's source)
    for (_, new) in xf.objcopies
        old = _object_source(xf, new)
        for name in partnames(cont)
            newname = if startswith(name, old * "/")
                new * name[(ncodeunits(old) + 1):end]
            elseif name == "ObjectReplacements/" * old
                "ObjectReplacements/" * new
            else
                nothing
            end
            newname === nothing && continue
            endswith(name, "/") && continue
            push!(
                parts,
                PackagePart(
                    newname,
                    _patched_part_data(xf, name, content);
                    mediatype=mediatype(name),
                    keep=keepif(new),
                ),
            )
        end
        mt = get(mts, old * "/", "")
        isempty(mt) || push!(parts, manifest_entry(new * "/", mt; keep=keepif(new)))
    end
    # pictures added, once each
    for (name, mt, b) in _used_media(xf)
        name in names || push!(parts, PackagePart(name, b; mediatype=mt, compress=false))
    end
    # charts added
    append!(parts, _chart_parts(xf, o -> keepif(o)))
    # a part the package lacks, made new in the file's version (or the default, for one it can't write)
    v = xf.version in WRITABLE_ODF_VERSIONS ? xf.version : DEFAULT_ODF_VERSION
    have = partnames(cont)
    # settings.xml, when views were set
    _views_edited(xf) &&
        !("settings.xml" in have) &&
        push!(parts, PackagePart("settings.xml", _settings_views(xf, _new_settings_xml(v))))
    # meta.xml, when properties were set
    _meta_edited(xf) &&
        !("meta.xml" in have) &&
        push!(parts, PackagePart("meta.xml", new_meta_xml(xf, v)))
    # styles.xml, when it needs named styles or page styles
    (has_named_styles(xf.styles) || _pages_edited(xf)) &&
        !("styles.xml" in have) &&
        push!(parts, PackagePart("styles.xml", _new_styles(xf, v)))
    return parts
end

"""
    writeods(dest, ods::ODSFile; overwrite=false, version="1.4", display_text=true, keep_results=false) -> path or nothing

Write `ods` to `dest`, a file path or an `IO`.

- The format follows the extension of a path: `.ods`, `.ots` (a template) or `.fods` (flat
  XML). Writing to an `IO` keeps the format the file was read in (`.ods` for a new one).
- A file that was read is written by patching it: what OpenDocumentSpreadsheets does not edit is
  kept exactly as it was, except formulas' results (below). It can be written as a template or a document, and zipped or flat:
  an `.ods` saved as `.fods` is one XML document, with its pictures and charts inside it, as
  LibreOffice's *Save As* ▸ *Flat XML ODF Spreadsheet* writes it, and a `.fods` can be saved as
  `.ods` again. Its links to files beside it still point at them. What a flat file has no place
  for is left out, as LibreOffice leaves it out: the thumbnail, and a dialog, a toolbar, a
  signature or a part another program added, which a warning names.
- A new file is written in ODF 1.4, or 1.3 with `version="1.3"`.
- `display_text=false` leaves out the display text (`text:p`) of the number, date, time and
  boolean cells that OpenDocumentSpreadsheets writes; readers recompute it from the value. Files are then
  smaller (about half, for numeric data) and faster to write.
- Results of formulas that an edit may have put out of date are left out, so that LibreOffice calculates
  them when it opens the file: every formula's, once a value, a formula, a defined name, or the rows,
  columns or sheets have changed. The formulas read as `missing` in the saved file until a spreadsheet
  program has saved it again; `ods` itself still reads as before. `keep_results=true` saves the old
  results. See [`clearFormulaValues`](@ref).
- An existing file at `dest` is only replaced with `overwrite=true`.

A path becomes the file's new `source` (for [`saveods`](@ref)). Returns the absolute path,
or `nothing` for an `IO`.

```julia
ods = openods("budget.ods"; mode = "rw")
ods["Income"]["D1"] = "Checked"
writeods("budget-checked.ods", ods)      # a copy: budget.ods is unchanged
writeods("budget.fods", ods)             # flat XML, to keep in version control

writeods("template.ots", newods("Sheet1"); overwrite = true)   # a template
```
"""
function writeods(
    dest::Union{AbstractString,IO},
    xf::ODSFile;
    overwrite::Bool=false,
    version::AbstractString=DEFAULT_ODF_VERSION,
    display_text::Bool=true,
    keep_results::Bool=false,
)
    _require_whole(xf, "save the file")
    _check_overwrite(dest, overwrite)
    if keep_results || !_results_out_of_date(xf)
        _writeods(dest, xf, version, display_text)
    else
        _without_results(() -> _writeods(dest, xf, version, display_text), xf)
    end
    if dest isa AbstractString
        xf.source = String(dest)
        xf.source_io = nothing
        return abspath(dest)
    end
    return nothing
end

function _writeods(
    dest::Union{AbstractString,IO}, xf::ODSFile, version::AbstractString, display::Bool
)
    fmt = _output_format(dest, xf)
    mt = _mediatype(fmt)
    if isnewfile(xf)
        _check_version(version)
        _set_link_base!(xf.styles, fmt === :fods)      # relative hrefs in the output's form
        if fmt === :fods
            write_flat(dest, io -> write_new_flat(io, xf, version, mt; display))
        else
            # charts: content.xml is written first, and notes the objects its frames embed
            seen = Set{String}()
            content = if isempty(xf.chartobjs)
                (io -> write_new_content(io, xf, version; display))
            else
                (
                    io -> _write_chunked(
                        o -> write_new_content(o, xf, version; display),
                        _HrefScan(io, seen),
                    )
                )
            end
            parts = [
                PackagePart("content.xml", content),
                PackagePart("styles.xml", _new_styles(xf, version)),
                PackagePart("meta.xml", new_meta_xml(xf, version)),
            ]
            _views_edited(xf) && push!(
                parts,
                PackagePart(
                    "settings.xml", _settings_views(xf, _new_settings_xml(version))
                ),
            )
            for (name, mt, b) in _used_media(xf)        # pictures
                push!(parts, PackagePart(name, b; mediatype=mt, compress=false))
            end
            append!(parts, _chart_parts(xf, o -> (() -> o in seen)))
            write_package(dest, parts; mediatype=mt, version)
        end
    else
        wasflat = xf.container.format === :fods
        # the file's own version, in both forms
        v = something(xf.version, DEFAULT_ODF_VERSION)
        if wasflat != (fmt === :fods)
            _write_converted(dest, xf, fmt, mt, v; display)
        elseif fmt === :fods
            write_flat(dest, io -> _write_flat_patched(io, xf; display))
        else
            # the manifest gives content.xml's version, which the file keeps: LibreOffice refuses a
            # package whose two differ. A file without one (ODF 1.0/1.1) gets 1.4.
            write_package(
                dest,
                _patched_parts(xf; display);
                mediatype=mt,
                version=v,
                check_version=false,
            )
        end
    end
    return nothing
end

# A file that was read, saved in the other container form: the patched save in its own form,
# converted. What the other form can't hold is dropped, as LibreOffice drops it; a warning names what
# was the user's.
function _write_converted(
    dest,
    xf::ODSFile,
    fmt::Symbol,
    mt::AbstractString,
    v::AbstractString;
    display::Bool=true,
)
    if fmt === :fods
        parts = _materialize(_patched_parts(xf; display))
        lost = String[]
        write_flat(dest, io -> append!(lost, _write_flat_from_parts(io, parts, mt, v)))
        _warn_dropped(lost, "flat XML (.fods)")
    else
        buf = IOBuffer()
        _write_chunked(o -> _write_flat_patched(o, xf; display), buf)
        parts, lost = _parts_from_flat(String(take!(buf)), v)
        write_package(dest, parts; mediatype=mt, version=v, check_version=false)
        _warn_dropped(lost, "a zipped package")
    end
    return nothing
end

function _warn_dropped(lost, form)
    isempty(lost) && return nothing
    shown =
        join(first(lost, 10), ", ") *
        (length(lost) > 10 ? " and $(length(lost) - 10) more" : "")
    @warn "Saved as $form without what that form doesn't hold, as LibreOffice saves it: $shown. Save as the original form to keep them."
    return nothing
end

"""
    saveods(ods::ODSFile; keep_results=false)

Save `ods` back to where it was opened from: its file, or the `IO` it was read from (which
must be writable and seekable; its content is replaced). A file made with
[`newods`](@ref) has nowhere to go: use [`writeods`](@ref). Results of formulas that an edit may have
put out of date are left out, unless `keep_results=true`, as in [`writeods`](@ref).
"""
function saveods(xf::ODSFile; keep_results::Bool=false)
    _require_writable(xf, "save the file")
    if xf.source_io !== nothing
        io = xf.source_io
        # the file is made in full first, so a failure leaves the source as it was
        buf = IOBuffer()
        writeods(buf, xf; keep_results)
        try
            seekstart(io)
            truncate(io, 0)
        catch e
            e isa InterruptException && rethrow()
            throw(
                ODSError(
                    "Can't save back to the source `IO`: it must be writable and seekable. Use `writeods` to write elsewhere. ($(sprint(showerror, e)))",
                ),
            )
        end
        write(io, take!(buf))
        xf.source_io = io
        return nothing
    end
    (xf.source == "blank.ods" || xf.source in ("IOBuffer", "IO")) &&
        throw(ODSError("This file has no file name to save to. Use `writeods(path, xf)`."))
    return writeods(xf.source, xf; overwrite=true, keep_results)
end
