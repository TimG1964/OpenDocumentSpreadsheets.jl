# Saving a file that was read in the other container form: a zipped package
# (.ods/.ots) as one flat document (.fods), and a flat document as a package. The patched save is made
# in the file's own form, as for any save, and its output is then converted. Unedited XML is
# copied as it is, in slices of the source text, with these changes, as LibreOffice's conversion makes
# them:
#   - the parts' root children become the flat document's, in LibreOffice's order, and back. Automatic
#     styles go to styles.xml when office:styles or office:master-styles refer to them, and to content.xml
#     when the body does; styles referred to from both go to both. A name in both parts is renamed in
#     styles.xml's part. Font faces are one per name (styles.xml's on a clash), and in both parts
#   - embedded objects are inline (`draw:object` > `office:document`, or the object's own root, such as
#     MathML), and back as `Object N` in document order
#   - pictures, replacement pictures and OLE objects are `office:binary-data`, and back as parts
#   - Basic libraries are `office:scripts`, and back as `Basic/`
#   - a relative href keeps pointing at the same file from a document in the same folder: a package's
#     hrefs are relative to the package (`../report.pdf`), a flat file's to its folder
# What a flat file has no place for is dropped, as LibreOffice drops it; when that is the user's (a
# dialog, a toolbar, a signature, a part from another program) a warning names it (the user's ruling).

const _FLAT_ORDER = (
    "office:meta",
    "office:settings",
    "office:scripts",
    "office:font-face-decls",
    "office:styles",
    "office:automatic-styles",
    "office:master-styles",
    "office:body",
)

# A document's root: its start tag, its span and its children's (tag, span), in order. `src` is the
# text the spans index.
function _root_children(xml::String)
    c = XML.Cursor(xml)
    while XML.next!(c) !== nothing
        XML.nodetype(c) === XML.Element && break
    end
    XML.nodetype(c) === XML.Element ||
        throw(ODSError("A part of the file has no root element."))
    root = XML.LazyNode(c)
    src = parent(XML.sourcetext(root))
    rs = XML.sourcespan(root)
    tag = String(XML.tag(c))
    kids = Tuple{String,UnitRange{Int}}[]
    XML.for_each_child!(c) do ch
        XML.nodetype(ch) === XML.Element || return nothing
        push!(kids, (String(XML.tag(ch)), XML.sourcespan(XML.LazyNode(ch))))
        return XML.skip_element!(ch)
    end
    start = SubString(
        src, first(rs), first(rs) - 1 + _start_tag_end(SubString(src, first(rs), last(rs)))
    )
    return (; src, tag, span=rs, start, kids)
end

# The namespace declarations of a start tag, as written (` xmlns:p="uri"` each).
function _ns_decls(start::AbstractString)
    return [(k, v) for (k, v) in _raw_attrs(start) if startswith(k, "xmlns")]
end

# The children of an element's text (`<x>…</x>`): (tag, text) each, in order.
function _element_children(text::AbstractString)
    isempty(text) && return Tuple{String,SubString{String}}[]
    r = _root_children(String(text))
    return [(t, SubString(r.src, first(sp), last(sp))) for (t, sp) in r.kids]
end

# An element's content (between its start and end tags; "" if it is empty).
function _element_inner(text::AbstractString)
    e = _start_tag_end(text)
    text[prevind(text, e)] == '/' && return SubString(text, 1, 0)
    b = findlast("</", text)
    return SubString(text, nextind(text, e), prevind(text, first(b)))
end

# An automatic style's kind and name, for clashes: style:style by family, data styles together.
function _style_key(tag::AbstractString, text::AbstractString)
    name = something(_tag_attr(text, "style:name"), "")
    kind = if tag == "style:style"
        "style:" * something(_tag_attr(text, "style:family"), "")
    elseif startswith(tag, "number:")
        "data"
    else
        String(tag)
    end
    return (kind, name)
end

# The attributes that name a style.
const _STYLE_REF_RX = r"\b([a-z]+:[a-z-]*(?:style-name|page-layout-name|list-style-name))=\"([^\"]*)\""

# `text` with references to the styles `renames` names (old => new) changed: data styles only from
# `style:data-style-name`, page layouts only from `style:page-layout-name`, other styles from the rest.
function _renamed_refs(text::AbstractString, renames::Dict{Tuple{String,String},String})
    isempty(renames) && return text
    byname = Dict{String,Vector{Pair{String,String}}}()
    for ((kind, old), new) in renames
        push!(get!(byname, old, Pair{String,String}[]), kind => new)
    end
    return replace(
        text, _STYLE_REF_RX => function (m)
            mm = match(_STYLE_REF_RX, m)
            attr, v = mm.captures[1], XML.unescape(mm.captures[2])
            for (kind, new) in get(byname, v, Pair{String,String}[])
                ok = if attr == "style:data-style-name"
                    kind == "data"
                elseif attr == "style:page-layout-name"
                    kind == "style:page-layout"
                else
                    !(kind in ("data", "style:page-layout"))
                end
                ok && return attr * "=\"" * _escape_attr(new) * "\""
            end
            return m
        end
    )
end

#
# Zipped → flat
#

# The parts of a package being converted: name => bytes (nothing for a directory the manifest lists),
# and name => media type.
struct _Pkg
    data::Dict{String,Union{Nothing,Vector{UInt8}}}
    mt::Dict{String,String}
    used::Set{String}             # the parts converted
end
_pkg_text(p::_Pkg, name) = _ns_canonical(String(p.data[name]))     # (takes the bytes: each part is read once)
_pkg_has(p::_Pkg, name) = get(p.data, name, nothing) !== nothing
# an embedded object's text as written: it is copied, not patched (a formula's MathML keeps its default namespace)
_pkg_raw(p::_Pkg, name) = String(copy(p.data[name]))

# One document (`office:document`) merged from parts (texts, each a document of its own: content.xml,
# styles.xml, meta.xml, settings.xml), written to `io`: the main document, or an embedded object.
# `scripts`: Basic, in the form office:scripts holds it. `hrefs`: what is done with the text outside the
# objects (the main document's links and parts).
function _write_merged(
    io::IO,
    docs::Vector{Pair{Symbol,String}},
    rootattrs::AbstractString;
    scripts::AbstractString="",
    hrefs::Union{Nothing,Function}=nothing,
)
    roots = [role => _root_children(t) for (role, t) in docs]
    # namespaces: every part's, content.xml's first
    decls = Pair{String,String}[]
    seen = Set{String}()
    for (_, r) in sort(roots; by=x -> x.first === :content ? 0 : 1),
        (k, v) in _ns_decls(r.start)

        k in seen || (push!(decls, k => v); push!(seen, k))
    end
    if !isempty(scripts)
        for p in ("office", "script", "ooo")
            k = "xmlns:" * p
            k in seen || push!(decls, k => "\"" * _URI_OF_PREFIX[p] * "\"")
        end
    end
    print(io, _XMLDECL, "<office:document")
    for (k, v) in decls
        print(io, " ", k, "=", v)
    end
    print(io, rootattrs, ">")
    elems(role) = (
        i=findfirst(x -> x.first === role, roots);
        if i === nothing
            Tuple{String,SubString{String}}[]
        else
            (
                r=roots[i].second;
                [(t, SubString(r.src, first(sp), last(sp))) for (t, sp) in r.kids]
            )
        end
    )
    c, s, m, st = elems(:content), elems(:styles), elems(:meta), elems(:settings)
    find(v, tag) = (i=findfirst(x -> x[1] == tag, v); i === nothing ? nothing : v[i][2])
    # automatic styles: styles.xml's renamed where content.xml has the name
    ca = find(c, "office:automatic-styles")
    sa = find(s, "office:automatic-styles")
    cstyles = ca === nothing ? Tuple{String,SubString{String}}[] : _element_children(ca)
    sstyles = sa === nothing ? Tuple{String,SubString{String}}[] : _element_children(sa)
    taken = Set(_style_key(t, x) for (t, x) in cstyles)
    union!(taken, Set(_style_key(t, x) for (t, x) in sstyles))
    renames = Dict{Tuple{String,String},String}()
    ckeys = Set(_style_key(t, x) for (t, x) in cstyles)
    for (t, x) in sstyles
        key = _style_key(t, x)
        key in ckeys || continue
        k = 1
        while (key[1], key[2] * "_S$k") in taken
            k += 1
        end
        push!(taken, (key[1], key[2] * "_S$k"))
        renames[key] = key[2] * "_S$k"
    end
    sren(x) = _renamed_refs(x, renames)
    function renamed_def(t, x)
        key = _style_key(t, x)
        haskey(renames, key) || return sren(x)
        e = _start_tag_end(x)
        return _set_attrs(
            SubString(x, 1, e),
            Pair{String,Union{Nothing,String}}["style:name" => _escape_attr(renames[key])],
        ) * sren(SubString(x, nextind(x, e)))
    end
    out(x) = hrefs === nothing ? print(io, x) : hrefs(io, x)
    for tag in _FLAT_ORDER
        if tag == "office:meta"
            x = something(find(m, tag), find(c, tag), Some(nothing))
            x === nothing || print(io, x)
        elseif tag == "office:settings"
            x = something(find(st, tag), find(c, tag), Some(nothing))
            x === nothing || print(io, x)
        elseif tag == "office:scripts"
            x = find(c, tag)
            if x === nothing
                isempty(scripts) ||
                    print(io, "<office:scripts>", scripts, "</office:scripts>")
            elseif isempty(scripts)
                out(x)
            else
                inner = _element_inner(x)
                print(io, "<office:scripts>", scripts)
                out(inner)
                print(io, "</office:scripts>")
            end
        elseif tag == "office:font-face-decls"
            fs, fc = find(s, tag), find(c, tag)
            base = something(fs, fc, Some(nothing))
            base === nothing && continue
            names = Set(
                something(_tag_attr(x, "style:name"), "") for
                (_, x) in _element_children(base)
            )
            more = if fs === nothing || fc === nothing
                ""
            else
                join(
                    x for (_, x) in _element_children(fc) if
                    !(something(_tag_attr(x, "style:name"), "") in names)
                )
            end
            if isempty(more)
                print(io, base)
            else
                print(
                    io,
                    "<office:font-face-decls>",
                    _element_inner(base),
                    more,
                    "</office:font-face-decls>",
                )
            end
        elseif tag == "office:automatic-styles"
            (ca === nothing && sa === nothing) && continue
            print(io, "<office:automatic-styles>")
            # content.xml's, then styles.xml's, as LibreOffice's flat files have them
            foreach(((_, x),) -> out(x), cstyles)
            foreach(((t, x),) -> out(renamed_def(t, x)), sstyles)
            print(io, "</office:automatic-styles>")
        elseif tag == "office:styles" || tag == "office:master-styles"
            x = something(find(s, tag), find(c, tag), Some(nothing))
            x === nothing || out(sren(x))
        else    # the body, after any other element content.xml has
            for (t, x) in c
                (t in _FLAT_ORDER) || out(x)
            end
            x = find(c, tag)
            x === nothing || out(x)
        end
    end
    print(io, "</office:document>")
    return nothing
end

# An embedded object (`dir`, its parts in the package), inline: an ODF document merged from its parts,
# or its content's root element as it is (a formula's MathML).
function _inline_part_object(p::_Pkg, dir::AbstractString)
    cname = dir * "/content.xml"
    _pkg_has(p, cname) || return nothing
    push!(p.used, cname)
    t = _pkg_raw(p, cname)
    r = _root_children(t)
    if r.tag != "office:document-content"
        return String(SubString(r.src, first(r.span), last(r.span)))
    end
    docs = Pair{Symbol,String}[:content => t]
    for (role, n) in ((:styles, "styles.xml"), (:meta, "meta.xml"))
        name = dir * "/" * n
        _pkg_has(p, name) && (push!(docs, role => _pkg_raw(p, name)); push!(p.used, name))
    end
    v = _tag_attr(r.start, "office:version")
    attrs =
        (v === nothing ? "" : " office:version=\"" * _escape_attr(v) * "\"") *
        " office:mimetype=\"" *
        _escape_attr(get(p.mt, dir * "/", "")) *
        "\""
    io = IOBuffer()
    _write_merged(io, docs, attrs)
    s = String(take!(io))
    return s[(ncodeunits(_XMLDECL) + 1):end]
end

# A relative href (no scheme, not absolute, not internal), as both forms hold them.
function _relative_href(h::AbstractString)
    return !isempty(h) &&
           !startswith(h, '#') &&
           !startswith(h, '/') &&
           match(r"^[A-Za-z][A-Za-z0-9+.-]*:", h) === nothing
end

# The start tag `tag` without its xlink attributes (`close`: as a start tag, not self-closing).
function _without_xlink(tag::AbstractString; close::Bool=true)
    attrs = [(k, v) for (k, v) in _raw_attrs(tag) if !startswith(k, "xlink:")]
    name = match(r"^<([^\s/>]+)", tag).captures[1]
    return string("<", name, join(" $k=$v" for (k, v) in attrs), close ? ">" : "/>")
end

# The element text `text` (a document's part, outside any object) written to `io` with its hrefs in
# the flat form: objects and pictures that are the package's parts inline, relative files from the
# document's folder (`../x` → `x`).
function _flat_hrefs(io::IO, text::AbstractString, p::_Pkg, objdirs::Set{String})
    i = 1
    n = ncodeunits(text)
    while (r = findnext("xlink:href=\"", text, i)) !== nothing
        q = findnext('"', text, last(r) + 1)
        q === nothing && break
        a = findprev('<', text, first(r))
        a === nothing && break
        e = a - 1 + _start_tag_end(SubString(text, a))
        href = XML.unescape(String(SubString(text, last(r) + 1, prevind(text, q))))
        target = startswith(href, "./") ? href[3:end] : href
        tag = SubString(text, a, e)
        name = match(r"^<([^\s/>]+)", tag).captures[1]
        selfclosing = text[prevind(text, e)] == '/'
        if name == "draw:object" && target in objdirs
            inl = _inline_part_object(p, target)
            if inl !== nothing
                print(io, SubString(text, i, prevind(text, a)), _without_xlink(tag))
                if selfclosing
                    print(io, inl, "</draw:object>")
                    i = nextind(text, e)
                else
                    z = findnext("</draw:object>", text, e)
                    print(
                        io,
                        SubString(text, nextind(text, e), prevind(text, first(z))),
                        inl,
                        "</draw:object>",
                    )
                    i = nextind(text, last(z))
                end
                continue
            end
        elseif _pkg_has(p, target) && !endswith(target, "/")
            push!(p.used, target)
            print(
                io,
                SubString(text, i, prevind(text, a)),
                _without_xlink(tag),
                "<office:binary-data>",
                base64encode(p.data[target]),
                "</office:binary-data>",
            )
            selfclosing && print(io, "</", name, ">")
            i = nextind(text, e)
            continue
        elseif startswith(href, "../")
            print(io, SubString(text, i, prevind(text, first(r))), "xlink:href=\"")
            _escape_attr(io, href[4:end])
            print(io, "\"")
            i = q + 1
            continue
        end
        print(io, SubString(text, i, q))
        i = q + 1
    end
    i <= n && print(io, SubString(text, i, n))
    return nothing
end

# Basic libraries (`Basic/`) as office:scripts holds them; the parts they take are noted as used, and a
# library whose modules can't be read (a password) is left out.
function _basic_flat(p::_Pkg)
    lc = "Basic/script-lc.xml"
    _pkg_has(p, lc) || return ""
    push!(p.used, lc)
    io = IOBuffer()
    for (_, lib) in _element_children(_pkg_text(p, lc))
        name = something(_tag_attr(lib, "library:name"), "")
        if _tag_attr(lib, "library:link") == "true"
            print(
                io,
                "<ooo:library-linked ooo:name=\"",
                _escape_attr(name),
                "\" xlink:href=\"",
                _escape_attr(something(_tag_attr(lib, "xlink:href"), "")),
                "\" xlink:type=\"simple\"",
                if _tag_attr(lib, "library:readonly") == "true"
                    " ooo:read-only=\"true\""
                else
                    ""
                end,
                "/>",
            )
            continue
        end
        lb = "Basic/" * name * "/script-lb.xml"
        _pkg_has(p, lb) || continue
        lbt = _pkg_text(p, lb)
        _tag_attr(
            lbt[findfirst("<library:library", lbt)[1]:end], "library:passwordprotected"
        ) == "true" && continue
        push!(p.used, lb)
        print(io, "<ooo:library-embedded ooo:name=\"", _escape_attr(name), "\">")
        for (_, el) in _element_children(lbt)
            m = something(_tag_attr(el, "library:name"), "")
            mp = "Basic/" * name * "/" * m * ".xml"
            _pkg_has(p, mp) || continue
            push!(p.used, mp)
            mt = String(copy(p.data[mp]))
            k = findfirst("<script:module", mt)
            k === nothing && continue
            src = _element_inner(SubString(mt, first(k)))
            print(
                io,
                "<ooo:module ooo:name=\"",
                _escape_attr(m),
                "\"><ooo:source-code>",
                src,
                "</ooo:source-code></ooo:module>",
            )
        end
        print(io, "</ooo:library-embedded>")
    end
    libs = String(take!(io))
    isempty(libs) && return ""
    return "<office:script script:language=\"ooo:Basic\"><ooo:libraries xmlns:ooo=\"" *
           _URI_OF_PREFIX["ooo"] *
           "\" xmlns:xlink=\"http://www.w3.org/1999/xlink\">" *
           libs *
           "</ooo:libraries></office:script>"
end

# What LibreOffice's flat file has no place for, without a warning: the package's own files, the
# thumbnail and what LibreOffice regenerates.
function _silently_dropped(name::AbstractString)
    return endswith(name, "/") ||
           name in ("mimetype", "META-INF/manifest.xml", "manifest.rdf", "layout-cache") ||
           startswith(name, "Thumbnails/") ||
           startswith(name, "Pictures/") ||
           startswith(name, "ObjectReplacements/")
end

"""
    _write_flat_from_parts(io, parts, mediatype, version)

A zipped package's parts (`(name, data, media type)`, as `_materialize` gives them) written to `io` as
one flat document. Returns the names of the parts dropped that hold the user's content.
"""
function _write_flat_from_parts(
    io::IO, parts, mediatype::AbstractString, version::AbstractString
)
    p = _Pkg(
        Dict{String,Union{Nothing,Vector{UInt8}}}(), Dict{String,String}(), Set{String}()
    )
    for (name, data, mt) in parts
        p.data[name] = data
        p.mt[name] = mt
    end
    objdirs = Set(
        String(chop(n)) for (n, mt) in p.mt if
        endswith(n, "/") && startswith(mt, "application/vnd.oasis.opendocument.")
    )
    # OLE objects (not ODF): a part the manifest lists with their type, inlined as binary data
    docs = Pair{Symbol,String}[]
    for (role, n) in (
        (:content, "content.xml"),
        (:styles, "styles.xml"),
        (:meta, "meta.xml"),
        (:settings, "settings.xml"),
    )
        _pkg_has(p, n) && (push!(docs, role => _pkg_text(p, n)); push!(p.used, n))
    end
    scripts = _basic_flat(p)
    attrs =
        " office:version=\"" *
        _escape_attr(version) *
        "\" office:mimetype=\"" *
        _escape_attr(mediatype) *
        "\""
    _write_merged(io, docs, attrs; scripts, hrefs=(o, x) -> _flat_hrefs(o, x, p, objdirs))
    # an object's settings (a formula's) are LibreOffice's to regenerate
    lost = String[]
    for (name, data, _) in parts
        (name in p.used || data === nothing || _silently_dropped(name)) && continue
        i = findfirst('/', name)
        i !== nothing &&
            name[1:prevind(name, i)] in objdirs &&
            endswith(name, "/settings.xml") &&
            continue
        push!(lost, name)
    end
    return lost
end

#
# Flat → zipped
#

# The end of the element `tag` that starts at `a` in `text` (the index of its last `>`), counting
# nested elements of the same name.
function _element_end(text::AbstractString, a::Int, tag::AbstractString)
    e = a - 1 + _start_tag_end(SubString(text, a))
    text[prevind(text, e)] == '/' && return e
    depth = 1
    i = e + 1
    open_ = "<" * tag
    close_ = "</" * tag * ">"
    while depth > 0
        c = findnext(close_, text, i)
        c === nothing && throw(ODSError("Malformed XML: <$tag> is not closed."))
        o = findnext(open_, text, i)
        while o !== nothing && first(o) < first(c)
            nx = nextind(text, last(o))
            ch = nx <= ncodeunits(text) ? text[nx] : ' '
            if ch in (' ', '>', '/', '\n', '\t', '\r')
                oe = first(o) - 1 + _start_tag_end(SubString(text, first(o)))
                text[prevind(text, oe)] == '/' || (depth += 1)
            end
            o = findnext(open_, text, nx)
        end
        depth -= 1
        i = last(c) + 1
    end
    return i - 1
end

const _OBJ_REPL_MT = "application/x-openoffice-gdimetafile;windows_formatname=\"GDIMetaFile\""
const _PIC_EXT = Dict(
    "image/png" => ".png",
    "image/jpeg" => ".jpg",
    "image/gif" => ".gif",
    "image/svg+xml" => ".svg",
    "image/bmp" => ".bmp",
    "image/tiff" => ".tif",
    "image/webp" => ".webp",
    "image/x-emf" => ".emf",
    "image/x-wmf" => ".wmf",
    "image/emf" => ".emf",
    "image/wmf" => ".wmf",
)

_decode_b64(s::AbstractString) = base64decode(filter(c -> !isspace(c), s))

# A picture's part name: LibreOffice's pattern for the pictures `addImage` takes, else a name
# from its bytes; the same bytes, the same name.
function _flat_picture_name(b::Vector{UInt8}, mime)
    try
        ext, _ = _image_type(b)
        w, h = _image_dims(b)
        return _picture_name(b, ext, w, h)
    catch e
        e isa ODSError || e isa BoundsError || rethrow()
    end
    ext = mime === nothing ? "" : get(_PIC_EXT, mime, "")
    return "Pictures/" * uppercase(bytes2hex(sha1(b)))[1:32] * ext
end

# A flat document's objects, pictures and links in a package's form (pass 1: objects and replacement
# pictures, and relative links between them; pass 2: other binary data), and the parts they make.
function _package_hrefs(
    text::String, parts::Vector{PackagePart}, lost::Vector{String}, pics::Set{String}
)
    return _binary_data_parts(_linked_objects(text, parts, lost), parts, pics)
end

# Pass 1: objects and their replacement pictures, and relative links between them.
function _linked_objects(text::String, parts::Vector{PackagePart}, lost::Vector{String})
    io = IOBuffer()
    k = 0
    i = 1
    n = ncodeunits(text)
    rx = r"<draw:object(?:-ole)?[\s/>]|xlink:href=\""
    occursin(rx, text) || return text
    while (m = findnext(rx, text, i)) !== nothing
        if text[first(m)] == 'x'                                  # a link between objects
            q = findnext('"', text, last(m) + 1)
            href = XML.unescape(String(SubString(text, last(m) + 1, prevind(text, q))))
            print(io, SubString(text, i, last(m)))
            _escape_attr(io, _relative_href(href) ? "../" * href : href)
            print(io, "\"")
            i = q + 1
            continue
        end
        a = first(m)
        tagname = if startswith(SubString(text, a), "<draw:object-ole")
            "draw:object-ole"
        else
            "draw:object"
        end
        z = _element_end(text, a, tagname)
        e = a - 1 + _start_tag_end(SubString(text, a))
        whole = SubString(text, a, z)
        starttag = SubString(text, a, e)
        print(io, SubString(text, i, prevind(text, a)))
        i = nextind(text, z)
        if text[prevind(text, e)] == '/' || occursin("xlink:href=", starttag)    # linked, not inline
            _write_relative_up(io, whole)
            continue
        end
        obj = "Object $(k + 1)"
        rest = if tagname == "draw:object-ole"
            _ole_part!(parts, obj, whole, e - a + 1)
        else
            _inline_object_parts!(parts, obj, whole)
        end
        if rest === nothing
            push!(lost, "an object in a frame")
            continue
        end
        k += 1
        print(
            io,
            _without_xlink(starttag)[1:(end - 1)],
            " xlink:href=\"./",
            _escape_attr(obj),
            "\" xlink:type=\"simple\" xlink:show=\"embed\" xlink:actuate=\"onLoad\">",
            rest,
            "</",
            tagname,
            ">",
        )
        # its replacement picture, the next element
        j = i
        while j <= n && text[j] in (' ', '\n', '\r', '\t')
            j += 1
        end
        if startswith(SubString(text, min(j, n + 1)), "<draw:image")
            ze = _element_end(text, j, "draw:image")
            if _replacement_part!(
                io, parts, obj, SubString(text, i, prevind(text, j)), SubString(text, j, ze)
            )
                i = nextind(text, ze)
            end
        end
    end
    i <= n && print(io, SubString(text, i, n))
    return String(take!(io))
end

# The part of the OLE object in `whole`, a `draw:object-ole` whose start tag ends at `e`: what else the
# element holds, or `nothing` if it has no data.
function _ole_part!(parts::Vector{PackagePart}, obj::String, whole::AbstractString, e::Int)
    bd = findfirst("<office:binary-data>", whole)
    bd === nothing && return nothing
    be = findnext("</office:binary-data>", whole, last(bd))
    push!(
        parts,
        PackagePart(
            obj,
            _decode_b64(SubString(whole, last(bd) + 1, prevind(whole, first(be)))),
            "application/vnd.sun.star.oleobject",
            true,
            nothing,
        ),
    )
    return SubString(whole, nextind(whole, e), prevind(whole, first(bd))) * SubString(
        whole, nextind(whole, last(be)), prevind(whole, findlast("</", whole)[1])
    )
end

# The parts of the document in `whole`, a `draw:object`: what else the element holds, or `nothing` if
# it holds no document that can be a part.
function _inline_object_parts!(
    parts::Vector{PackagePart}, obj::String, whole::AbstractString
)
    kids = _element_children(whole)
    j = findfirst(
        ((tag, _),) -> !(tag in ("loext:p", "text:p", "svg:title", "svg:desc")), kids
    )
    (j === nothing || !_object_parts!(parts, obj, String(kids[j][2]), kids[j][1])) &&
        return nothing
    return join(xml for (q, (_, xml)) in enumerate(kids) if q != j)
end

# Writes an object's replacement picture, the `draw:image` in `img`, as a link to a part, after the
# space before it: whether it held the picture's data.
function _replacement_part!(
    io::IO,
    parts::Vector{PackagePart},
    obj::String,
    space::AbstractString,
    img::AbstractString,
)
    bd = findfirst("<office:binary-data>", img)
    bd === nothing && return false
    be = findnext("</office:binary-data>", img, last(bd))
    push!(
        parts,
        PackagePart(
            "ObjectReplacements/" * obj,
            _decode_b64(SubString(img, last(bd) + 1, prevind(img, first(be)))),
            _OBJ_REPL_MT,
            true,
            nothing,
        ),
    )
    e = _start_tag_end(img)
    print(
        io,
        space,
        _without_xlink(SubString(img, 1, e))[1:(end - 1)],
        " xlink:href=\"./ObjectReplacements/",
        _escape_attr(obj),
        "\" xlink:type=\"simple\" xlink:show=\"embed\" xlink:actuate=\"onLoad\">",
        SubString(img, nextind(img, e), prevind(img, first(bd))),
        SubString(img, nextind(img, last(be))),
    )
    return true
end

# Pass 2: other binary data (pictures, backgrounds, fill images) as `Pictures/` parts.
function _binary_data_parts(text::String, parts::Vector{PackagePart}, pics::Set{String})
    occursin("<office:binary-data>", text) || return text
    io = IOBuffer()
    i = 1
    n = ncodeunits(text)
    while (bd = findnext("<office:binary-data>", text, i)) !== nothing
        a = findprev('<', text, prevind(text, first(bd)))
        (a === nothing || text[nextind(text, a)] == '/') &&
            throw(ODSError("Malformed XML: binary data outside an element."))
        e = a - 1 + _start_tag_end(SubString(text, a))
        be = findnext("</office:binary-data>", text, last(bd))
        b = _decode_b64(SubString(text, last(bd) + 1, prevind(text, first(be))))
        starttag = SubString(text, a, e)
        mime = _tag_attr(starttag, "draw:mime-type")
        name = _flat_picture_name(b, mime)
        if !(name in pics)
            push!(pics, name)
            push!(
                parts,
                PackagePart(
                    name,
                    b,
                    something(mime, guess_mediatype(name)),
                    !_already_compressed(name),
                    nothing,
                ),
            )
        end
        show = if match(r"^<([^\s/>]+)", starttag).captures[1] == "draw:image"
            " xlink:show=\"embed\""
        else
            ""
        end
        print(
            io,
            SubString(text, i, prevind(text, a)),
            SubString(text, a, prevind(text, e)),
            " xlink:href=\"",
            _escape_attr(name),
            "\" xlink:type=\"simple\"",
            show,
            " xlink:actuate=\"onLoad\">",
            SubString(text, nextind(text, e), prevind(text, first(bd))),
        )
        i = nextind(text, last(be))
    end
    i <= n && print(io, SubString(text, i, n))
    return String(take!(io))
end

# A linked object's hrefs, relative to the package.
function _write_relative_up(io::IO, x::AbstractString)
    return print(
        io,
        replace(
            x,
            r"xlink:href=\"([^\"]*)\"" => function (m)
                h = XML.unescape(match(r"xlink:href=\"([^\"]*)\"", m).captures[1])
                return if _relative_href(h)
                    "xlink:href=\"" * _escape_attr("../" * h) * "\""
                else
                    m
                end
            end,
        ),
    )
end

# The parts of an inline object (`x`, an element `tag`) as `obj/`; whether it could be made.
function _object_parts!(
    parts::Vector{PackagePart}, obj::String, x::String, tag::AbstractString
)
    if tag == "office:document"
        r = _root_children(x)
        mt = something(
            _tag_attr(r.start, "office:mimetype"),
            "application/vnd.oasis.opendocument.chart",
        )
        v = _tag_attr(r.start, "office:version")
        for (name, data) in _split_flat(x, v; objects=false)
            push!(parts, PackagePart(obj * "/" * name, data, "text/xml", true, nothing))
        end
        push!(parts, manifest_entry(obj * "/", mt))
        return true
    elseif tag == "math" || endswith(tag, ":math")
        push!(
            parts,
            PackagePart(obj * "/content.xml", _XMLDECL * x, "text/xml", true, nothing),
        )
        push!(
            parts, manifest_entry(obj * "/", "application/vnd.oasis.opendocument.formula")
        )
        return true
    end
    return false
end

# Basic libraries (office:scripts' `ooo:Basic` script) as `Basic/` parts.
function _basic_parts(script::AbstractString)
    parts = PackagePart[]
    libs = IOBuffer()
    hdr = """<?xml version="1.0" encoding="UTF-8"?>\n"""
    for m in eachmatch(
        r"<ooo:library-(embedded|linked)\b[^>]*?(?:/>|>.*?</ooo:library-embedded>)"s, script
    )
        x = m.match
        name = something(_tag_attr(x, "ooo:name"), "")
        if m.captures[1] == "linked"
            print(
                libs,
                " <library:library library:name=\"",
                _escape_attr(name),
                "\" xlink:href=\"",
                _escape_attr(something(_tag_attr(x, "xlink:href"), "")),
                "\" xlink:type=\"simple\" library:link=\"true\" library:readonly=\"",
                _tag_attr(x, "ooo:read-only") == "true" ? "true" : "false",
                "\"/>\n",
            )
            continue
        end
        print(
            libs,
            " <library:library library:name=\"",
            _escape_attr(name),
            "\" library:link=\"false\"/>\n",
        )
        lb = IOBuffer()
        for mm in
            eachmatch(r"<ooo:module\b[^>]*>\s*<ooo:source-code>(.*?)</ooo:source-code>"s, x)
            mn = something(_tag_attr(mm.match, "ooo:name"), "")
            print(lb, " <library:element library:name=\"", _escape_attr(mn), "\"/>\n")
            push!(
                parts,
                PackagePart(
                    "Basic/$name/$mn.xml",
                    hdr *
                    """<!DOCTYPE script:module PUBLIC "-//OpenOffice.org//DTD OfficeDocument 1.0//EN" "module.dtd">\n""" *
                    "<script:module xmlns:script=\"http://openoffice.org/2000/script\" script:name=\"" *
                    _escape_attr(mn) *
                    "\" script:language=\"StarBasic\">" *
                    mm.captures[1] *
                    "</script:module>",
                    "text/xml",
                    true,
                    nothing,
                ),
            )
        end
        push!(
            parts,
            PackagePart(
                "Basic/$name/script-lb.xml",
                hdr *
                """<!DOCTYPE library:library PUBLIC "-//OpenOffice.org//DTD OfficeDocument 1.0//EN" "library.dtd">\n""" *
                "<library:library xmlns:library=\"http://openoffice.org/2000/library\" library:name=\"" *
                _escape_attr(name) *
                "\" library:readonly=\"false\" library:passwordprotected=\"false\">\n" *
                String(take!(lb)) *
                "</library:library>\n",
                "text/xml",
                true,
                nothing,
            ),
        )
    end
    isempty(parts) && return parts
    pushfirst!(
        parts,
        PackagePart(
            "Basic/script-lc.xml",
            hdr *
            """<!DOCTYPE library:libraries PUBLIC "-//OpenOffice.org//DTD OfficeDocument 1.0//EN" "libraries.dtd">\n""" *
            "<library:libraries xmlns:library=\"http://openoffice.org/2000/library\" xmlns:xlink=\"http://www.w3.org/1999/xlink\">\n" *
            String(take!(libs)) *
            "</library:libraries>\n",
            "text/xml",
            true,
            nothing,
        ),
    )
    return parts
end

# The automatic styles that styles `text` refers to, with those they refer to in turn (`defs`: name =>
# their XML, by name).
function _style_closure(texts, defs::Dict{String,Vector{String}})
    out = Set{String}()
    todo = String[]
    for t in texts
        _style_refs!(todo, t, defs)
    end
    while !isempty(todo)
        n = pop!(todo)
        (n in out || !haskey(defs, n)) && continue
        push!(out, n)
        for d in defs[n], m in eachmatch(_STYLE_REF_RX, d)
            r = XML.unescape(m.captures[2])
            r in out || push!(todo, r)
        end
    end
    return out
end

# The automatic styles (`defs`' names) that `text`'s attributes `…style-name` and `…page-layout-name` refer
# to, pushed to `out`: a scan for `-name="`, as a body has one at nearly every cell (no regex, no copy).
function _style_refs!(
    out::Vector{String}, text::AbstractString, defs::Dict{String,Vector{String}}
)
    i = 1
    while (r = findnext("-name=\"", text, i)) !== nothing
        a = first(r)
        q = findnext('"', text, last(r) + 1)
        q === nothing && break
        i = q + 1
        b = a - 1
        while b >= 1 && codeunit(text, b) != UInt8(':') && codeunit(text, b) > 0x20
            b -= 1
        end
        attr = SubString(text, b + 1, a - 1)                  # `style` of `table:style-name`, `page-layout`, …
        (endswith(attr, "style") || endswith(attr, "page-layout")) || continue
        v = SubString(text, last(r) + 1, q - 1)
        n = occursin('&', v) ? XML.unescape(String(v)) : v
        haskey(defs, n) || continue
        n in out || push!(out, String(n))
    end
    return out
end

"""
    _split_flat(text, version; objects = true) -> [(name, text)]

A flat document's parts: content.xml, styles.xml, and meta.xml and settings.xml when it has them. Each
part declares the document's namespaces and gives its version.
"""
function _split_flat(text::String, version; objects::Bool=true)
    r = _root_children(text)
    decls = join(" $k=$v" for (k, v) in _ns_decls(r.start))
    vattr = version === nothing ? "" : " office:version=\"" * _escape_attr(version) * "\""
    kid(tag) = (
        i=findfirst(x -> x[1] == tag, r.kids);
        i === nothing ? "" : SubString(r.src, first(r.kids[i][2]), last(r.kids[i][2]))
    )
    root(tag, body...) =
        string(_XMLDECL, "<", tag, decls, vattr, ">", body..., "</", tag, ">")      # one copy of each piece
    out = Tuple{String,String}[]
    autos = _element_children(kid("office:automatic-styles"))
    defs = Dict{String,Vector{String}}()
    for (_, x) in autos
        push!(get!(defs, something(_tag_attr(x, "style:name"), ""), String[]), String(x))
    end
    instyles = _style_closure((kid("office:styles"), kid("office:master-styles")), defs)
    body = kid("office:body")
    others = join(
        SubString(r.src, first(sp), last(sp)) for (t, sp) in r.kids if !(t in _FLAT_ORDER)
    )
    incontent = _style_closure((kid("office:scripts"), others, body), defs)
    nm(x) = something(_tag_attr(x, "style:name"), "")
    sautos = join(x for (_, x) in autos if nm(x) in instyles)
    # a style neither part refers to stays in content.xml, with the others
    cautos = join(x for (_, x) in autos if nm(x) in incontent || !(nm(x) in instyles))
    faces = kid("office:font-face-decls")
    wrap(tag, x) = isempty(x) ? "<$tag/>" : "<$tag>$x</$tag>"
    push!(
        out,
        (
            "content.xml",
            root(
                "office:document-content",
                kid("office:scripts"),
                faces,
                wrap("office:automatic-styles", cautos),
                others,
                body,
            ),
        ),
    )
    st = kid("office:styles")
    ms = kid("office:master-styles")
    (objects || !isempty(st) || !isempty(sautos) || !isempty(ms)) && push!(
        out,
        (
            "styles.xml",
            root(
                "office:document-styles",
                faces,
                st,
                wrap("office:automatic-styles", sautos),
                ms,
            ),
        ),
    )
    m = kid("office:meta")
    isempty(m) || push!(out, ("meta.xml", root("office:document-meta", m)))
    s = kid("office:settings")
    isempty(s) || push!(out, ("settings.xml", root("office:document-settings", s)))
    return out
end

"""
    _parts_from_flat(text, version) -> (parts, lost)

A flat document (`text`, the whole `office:document`) as a zipped package's parts, and what it holds that
couldn't be made a part (an object of an unknown kind).
"""
function _parts_from_flat(text::String, version)
    parts = PackagePart[]
    lost = String[]
    pics = Set{String}()
    t = _package_hrefs(text, parts, lost, pics)
    # Basic: office:scripts' `ooo:Basic` script as Basic/ parts
    k = findfirst(r"<office:script\b[^>]*script:language=\"ooo:Basic\"", t)
    if k !== nothing
        z = _element_end(t, first(k), "office:script")
        append!(parts, _basic_parts(SubString(t, first(k), z)))
        t = t[1:prevind(t, first(k))] * t[nextind(t, z):end]
        t = replace(
            t, r"<office:scripts>\s*</office:scripts>" => "<office:scripts/>"; count=1
        )
    end
    doc = [
        PackagePart(name, x, "text/xml", true, nothing) for
        (name, x) in _split_flat(t, version)
    ]
    return vcat(doc, parts), lost
end
