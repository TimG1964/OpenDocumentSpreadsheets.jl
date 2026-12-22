# Styled strings (StyledStrings.jl) as rich text: in a cell and a chart's titles, a styled string's
# faces become its runs. Each run holds only what its face changes from StyledStrings' default face,
# so the rest is the cell's, as in LibreOffice.
#
# A styled string is made to be shown anywhere, by whatever can show it (a table package's backends,
# say), so what LibreOffice can't hold is left out, not an error: a background colour, inverse text,
# a colour StyledStrings can't resolve; and all its formatting where none is kept (a point's label, a
# streamed sheet). A `RichTextString`, the package's own, is refused there instead.
#
# StyledStrings doesn't yet make public what this needs: `getface` (a region's faces merged, named
# faces and inheritance resolved), `load_customisations!` (the user's faces.toml) and the colour of a
# named colour (`rgbcolor` where it exists, else `HTML_BASIC_COLORS`). They are used here
# until it does (JuliaLang/StyledStrings.jl#134), and test/test_public_api.jl lists them.
#
# The mapping of faces to runs and the colour lookup follow XLSX.jl 0.13.4 (ext/StyledStringsSstsExt.jl),
# MIT License, Copyright (c) 2018-2026 Felipe Noronha Tavares and other contributors.
module StyledStringsExt

using OpenDocumentSpreadsheets:
    OpenDocumentSpreadsheets, RichTextString, RichTextRun, Worksheet, StreamSheet
using StyledStrings: StyledStrings, AnnotatedString, Face, SimpleColor, annotations

const O = OpenDocumentSpreadsheets

const _Styled = Union{AnnotatedString,SubString{<:AnnotatedString}}

O._rich(s::_Styled) = _rich_string(s)
function O._set_cell!(ws::Worksheet, row::Int, col::Int, s::_Styled)
    return O._set_cell!(ws, row, col, _rich_string(s))
end
function O._stream_cell!(
    io::IOBuffer, sh::StreamSheet, s::_Styled, colstyle::Int32=Int32(0)
)
    return O._stream_cell!(io, sh, String(s), colstyle)
end        # a streamed sheet keeps no runs: its text

# A styled string's runs: one per region, with what its faces change. An empty one is "".
function _rich_string(s::_Styled)
    isempty(s) && return String(s)
    StyledStrings.load_customisations!()
    base = StyledStrings.getface()
    runs = RichTextRun[]
    for (text, faces) in _regions(s)
        a = _face_atts(isempty(faces) ? base : StyledStrings.getface(faces), base)
        push!(runs, RichTextRun(text, isempty(a) ? nothing : a))
    end
    return RichTextString(runs)
end

# The string's regions, where the same faces apply: (text, faces in the order they were annotated).
# A region ends at its last character's first code unit.
function _regions(s::_Styled)
    str = String(s)
    n = ncodeunits(str)
    anns = [
        (r, v) for (r, l, v) in (_annotation(x) for x in annotations(s)) if
        l === :face && !isempty(r) && 1 <= first(r) && last(r) <= n
    ]
    ends = [nextind(str, last(r)) for (r, _) in anns]
    cuts = sort!(unique!([1; n + 1; [first(r) for (r, _) in anns]; ends]))
    out = Tuple{String,Vector{Any}}[]
    for k in 1:(length(cuts) - 1)
        a, b = cuts[k], cuts[k + 1]
        faces = Any[v for (i, (r, v)) in enumerate(anns) if first(r) <= a && b <= ends[i]]
        push!(out, (String(SubString(str, a, prevind(str, b))), faces))
    end
    return out
end

# An annotation as (region, label, value): a `(region, label => value)` tuple on Julia 1.10, a named
# tuple after.
_annotation(x::Tuple) = (x[1], first(x[2]), last(x[2]))
_annotation(x) = (x.region, x.label, x.value)

# StyledStrings' underline styles as LibreOffice's underlines.
const _UNDERLINE = Dict(
    :straight => "single",
    :double => "double",
    :curly => "wavy",
    :dotted => "dotted",
    :dashed => "dash",
)
const _BOLD = (:semibold, :bold, :extrabold, :black)          # 600 and heavier, as LibreOffice reads a weight

# The run attributes of face `f`: what differs from the default face `base`, of what LibreOffice can
# hold in a cell's text or a chart title. Its background colour (LibreOffice keeps none in text) and
# inverse (it has none) are left out, and so is a colour that can't be resolved.
function _face_atts(f::Face, base::Face)
    a = Pair{Symbol,Any}[]
    f.font === nothing || f.font == base.font || push!(a, :name => f.font)
    h = f.height isa Float64 ? round(Int, f.height * base.height) : f.height
    h === nothing ||
        h == base.height ||
        push!(a, :size => h % 10 == 0 ? Int64(h ÷ 10) : h / 10)
    f.weight in _BOLD && !(base.weight in _BOLD) && push!(a, :bold => true)
    f.slant in (:italic, :oblique) &&
        !(base.slant in (:italic, :oblique)) &&
        push!(a, :italic => true)
    fg = f.foreground
    if !(fg === nothing || _isdefault(fg) || fg == base.foreground)
        c = _rgb(fg)
        c === nothing || push!(a, :color => c)
    end
    u = f.underline
    if !(u === nothing || u === false || u == base.underline)
        c, st = if u isa Tuple
            u
        elseif u isa SimpleColor
            (u, :straight)
        else
            (nothing, :straight)
        end
        name = get(_UNDERLINE, st, "single")                  # a style LibreOffice lacks: a plain underline
        push!(a, :under => name == "single" ? true : name)
        if !(c === nothing || _isdefault(c))
            rgb = _rgb(c)
            rgb === nothing || push!(a, :underColor => rgb)
        end
    end
    f.strikethrough === true && base.strikethrough !== true && push!(a, :strike => true)
    return a
end

# The default foreground or background colour: the text's own, so no colour of the run's.
_isdefault(c::SimpleColor) = c.value in (:default, :foreground, :background)

_hex(r, g, b) = "#" * join(string(x; base=16, pad=2) for x in (r, g, b))

# A colour as "#rrggbb", a named one as StyledStrings draws it, through the faces of that name; or
# `nothing` for a name with no colour (unknown, or faces that name each other). `rgbcolor` gives an
# unknown name its fallback, magenta, which can't be told from a real one until StyledStrings offers a
# way (asked for in JuliaLang/StyledStrings.jl#134): then such a name gives `nothing` there too.
@static if isdefined(StyledStrings, :rgbcolor)
    function _rgb(c::SimpleColor)
        c.value isa Symbol || return _hex(c.value.r, c.value.g, c.value.b)
        t = StyledStrings.rgbcolor(c)
        return _hex(t.r, t.g, t.b)
    end
else
    function _rgb(c::SimpleColor, depth::Int=0)
        v = c.value
        v isa Symbol || return _hex(v.r, v.g, v.b)
        depth > 16 && return nothing
        fg = StyledStrings.getface(v).foreground          # the face of that name, if there is one
        fg === nothing || fg == c || _isdefault(fg) || return _rgb(fg, depth + 1)
        b = get(StyledStrings.HTML_BASIC_COLORS, v, nothing)
        return b === nothing ? nothing : _rgb(b, depth + 1)
    end
end

end # module
