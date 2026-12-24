# Rich text: XLSX.jl's `RichTextRun` and `RichTextString`, a cell's text in runs each with its
# own font attributes. In ODF a run is a `text:span` with an automatic text style; a line break starts a
# new paragraph.
# The types follow XLSX.jl 0.13.4 (src/types.jl, src/sst.jl), MIT License, Copyright (c) 2018-2026 Felipe
# Noronha Tavares and other contributors: names, fields, attributes, checks and messages.

const ValidRichTextAttributes = [
    :bold, :italic, :under, :underColor, :strike, :vertAlign, :color, :size, :name
]

# LibreOffice's underlines, by the names a chart's text properties give them (DrawingML's), as
# their `style:text-underline-style`, `-type` and `-width`. `:single` and `:double` are `setFont`'s words.
const _UNDERLINES = Dict(
    :sng => ("solid", "single", "auto"),
    :dbl => ("solid", "double", "auto"),
    :heavy => ("solid", "single", "bold"),
    :dotted => ("dotted", "single", "auto"),
    :dottedHeavy => ("dotted", "single", "bold"),
    :dash => ("dash", "single", "auto"),
    :dashHeavy => ("dash", "single", "bold"),
    :dashLong => ("long-dash", "single", "auto"),
    :dashLongHeavy => ("long-dash", "single", "bold"),
    :dotDash => ("dot-dash", "single", "auto"),
    :dotDashHeavy => ("dot-dash", "single", "bold"),
    :dotDotDash => ("dot-dot-dash", "single", "auto"),
    :dotDotDashHeavy => ("dot-dot-dash", "single", "bold"),
    :wavy => ("wave", "single", "auto"),
    :wavyHeavy => ("wave", "single", "bold"),
    :wavyDbl => ("wave", "double", "auto"),
    :single => ("solid", "single", "auto"),
    :double => ("solid", "double", "auto"),
)
const _UNDERLINE_NAMES = Dict(v => k for (k, v) in _UNDERLINES if k ∉ (:single, :double))

# A run's `:under` as an underline's name (`:sng`, `:dbl`, `:wavy`, …), `nothing` for none, or `missing`
# for a value that isn't one.
function _underline(v)
    v isa Bool && return v ? :sng : nothing
    v isa Integer && return if v == 1
        :sng
    elseif v == 0
        nothing
    else
        missing
    end
    v isa Union{AbstractString,Symbol} || return missing
    u = Symbol(v)
    u === :none && return nothing
    u === :single && return :sng
    u === :double && return :dbl
    return haskey(_UNDERLINES, u) ? u : missing
end

# The underline that text properties `p` hold, by its name, or `nothing`. A width other than bold
# reads as LibreOffice's automatic one, and a style without a double form as its single one.
function _underline_of(p::AbstractDict)
    s = get(p, "style:text-underline-style", "none")
    s == "none" && return nothing
    t = get(p, "style:text-underline-type", "single") == "double" ? "double" : "single"
    w = get(p, "style:text-underline-width", "auto") == "bold" ? "bold" : "auto"
    return get(_UNDERLINE_NAMES, (s, t, w), get(_UNDERLINE_NAMES, (s, "single", w), :sng))
end

# A run's underline (`:under`, `:underColor`) as text properties, in LibreOffice's order; none
# without one.
function _under_props(a::AbstractDict)
    u = _underline(get(a, :under, false))
    (u === nothing || u === missing) && return Pair{String,String}[]
    s, t, w = _UNDERLINES[u]
    c = get(a, :underColor, nothing)
    p = [
        "style:text-underline-style" => s,
        "style:text-underline-width" => w,
        "style:text-underline-color" =>
            c === nothing ? "font-color" : SheetCore.odf_color(c),
    ]
    t == "double" && push!(p, "style:text-underline-type" => "double")
    return p
end

# Where a styled string (StyledStrings.jl) is taken as text: its runs as a `RichTextString`, when
# the package's StyledStrings extension is loaded. Any other value is itself.
_rich(x) = x

"""
    RichTextRun(text::AbstractString, pairs::Union{Nothing,Vector{Pair{Symbol,Any}}} = nothing) -> RichTextRun

One run of a [`RichTextString`](@ref): its text and none, one or several font attributes:
- `:bold`, `:italic`, `:strike`: `true` to set it;
- `:under`: `true` for a single underline, or one of LibreOffice's underlines: `"single"` (`"sng"`),
  `"double"` (`"dbl"`), `"heavy"`, `"dotted"`, `"dottedHeavy"`, `"dash"`, `"dashHeavy"`, `"dashLong"`,
  `"dashLongHeavy"`, `"dotDash"`, `"dotDashHeavy"`, `"dotDotDash"`, `"dotDotDashHeavy"`, `"wavy"`,
  `"wavyHeavy"` or `"wavyDbl"`;
- `:underColor`: the underline's colour, as `:color` takes one (without it, the text's colour);
- `:vertAlign`: `"superscript"` or `"subscript"`;
- `:color`: a colour, as hex (`"FF0000"`, `"FFFF0000"`) or a name (`"red"`);
- `:size`: the font size in points, 1 to 10000, as in LibreOffice;
- `:name`: the font's name.

An attribute a run doesn't set is the cell's, as in LibreOffice.

With StyledStrings.jl loaded, a styled string (`styled"…"`) is taken wherever a `RichTextString`
is: its faces become runs.

```julia
rt = RichTextString(RichTextRun("Water is H"), RichTextRun("2", [:vertAlign => "subscript"]),
                    RichTextRun("O!", [:bold => true]))
sh["A1"] = rt
```
"""
struct RichTextRun
    text::String
    atts::Union{Nothing,Dict{Symbol,Any}}
    function RichTextRun(
        text::AbstractString, pairs::Union{Nothing,Vector{<:Pair{Symbol}}}=nothing
    )
        isempty(text) && throw(ODSError("Cannot create a RichTextRun with no text."))
        pairs === nothing && return new(String(text), nothing)
        atts = Dict{Symbol,Any}(pairs)
        for x in keys(atts)
            x in ValidRichTextAttributes || throw(
                ODSError(
                    "Unknown Rich Text Attribute: ':$x'. Valid attributes are :bold, :italic, :under, :underColor, :strike, :vertAlign, :color, :size, :name.",
                ),
            )
        end
        haskey(atts, :color) && SheetCore.odf_color(atts[:color])             # an invalid colour is an error here
        u = _underline(get(atts, :under, false))
        u === missing && throw(
            ODSError(
                "Invalid under value: $(repr(atts[:under])). Use true, \"single\", \"double\" or one of LibreOffice's underlines: " *
                join(
                    sort!([
                        repr(String(k)) for
                        k in keys(_UNDERLINES) if k ∉ (:sng, :dbl, :single, :double)
                    ]),
                    ", ",
                ) *
                ".",
            ),
        )
        if haskey(atts, :underColor)
            u === nothing && throw(
                ODSError("`:underColor` is an underline's colour: give `:under` too.")
            )
            SheetCore.odf_color(atts[:underColor])
        end
        v = get(atts, :vertAlign, nothing)
        v === nothing ||
            v in ("superscript", "subscript", "baseline") ||
            throw(
                ODSError(
                    "Invalid vertAlign: \"$v\". Must be \"superscript\", \"subscript\" or \"baseline\".",
                ),
            )
        s = get(atts, :size, nothing)
        s === nothing ||
            (s isa Real && 1 <= s <= 10000) ||
            throw(ODSError("Invalid size value: $s. Must be between 1 and 10000."))   # LibreOffice's range
        return new(String(text), atts)
    end
end

"""
    RichTextString(runs::RichTextRun...) -> RichTextString
    RichTextString(runs::Vector{RichTextRun}) -> RichTextString

A cell's text made of runs, each with its own font attributes (see [`RichTextRun`](@ref)). Its text is the runs' joined; a `"\\n"` starts a new line (a paragraph in ODF).

Written to a cell (`sheet["A1"] = rt`), each run with attributes is a span with a text style, as
LibreOffice keeps one. A string of one run is written as plain text, the run's
attributes the cell's font ([`setFont`](@ref)), but a superscript or subscript, which a cell style
can't hold. [`getRichTextString`](@ref) reads one back.
"""
struct RichTextString <: AbstractString
    text::String
    runs::Vector{RichTextRun}
    function RichTextString(text::String, runs::Vector{RichTextRun})
        (isempty(text) || isempty(runs)) &&
            throw(ODSError("Cannot create an empty RichTextString"))
        return new(text, runs)
    end
end
function RichTextString(runs::Vector{RichTextRun})
    isempty(runs) && throw(ODSError("Cannot create a RichTextString with no RichTextRuns"))
    return RichTextString(join(r.text for r in runs), runs)
end
RichTextString(runs::RichTextRun...) = RichTextString(collect(runs))

# An AbstractString: its text.
Base.String(s::RichTextString) = s.text
Base.ncodeunits(s::RichTextString) = ncodeunits(s.text)
Base.codeunit(s::RichTextString) = codeunit(s.text)
Base.codeunit(s::RichTextString, i::Integer) = codeunit(s.text, i)
Base.isvalid(s::RichTextString, i::Integer) = isvalid(s.text, i)
Base.iterate(s::RichTextString, i::Integer=1) = iterate(s.text, i)

# Attributes compared as they are written: colours as RGB, sizes as numbers, flags as true, an
# underline by its name (a single one as true).
function _norm_atts(a::Union{Nothing,Dict{Symbol,Any}})
    a === nothing && return Dict{Symbol,Any}()
    d = Dict{Symbol,Any}()
    for (k, v) in a
        if k in (:bold, :italic, :strike)
            v in (true, 1) && (d[k] = true)
        elseif k === :under
            u = _underline(v)
            u isa Symbol && (d[k] = u === :sng ? true : String(u))
        elseif k in (:color, :underColor)
            k === :underColor && !(_underline(get(a, :under, false)) isa Symbol) && continue
            d[k] = uppercase(lstrip(SheetCore.odf_color(v), '#'))
        elseif k === :size
            d[k] = Float64(v)
        elseif k === :vertAlign
            v == "baseline" || (d[k] = String(v))
        else
            d[k] = String(v)
        end
    end
    return d
end
function Base.:(==)(a::RichTextRun, b::RichTextRun)
    return a.text == b.text && _norm_atts(a.atts) == _norm_atts(b.atts)
end
function Base.hash(r::RichTextRun, h::UInt)
    return hash(_norm_atts(r.atts), hash(r.text, hash(:RichTextRun, h)))
end
Base.:(==)(a::RichTextString, b::RichTextString) = a.runs == b.runs
# As an AbstractString it equals its plain text (`rts == "ab"`), so it hashes as that text: values
# that are `isequal` must hash alike (a Set held it and "ab" twice). Two with the same text and
# different formats differ, and share a hash.
Base.hash(s::RichTextString, h::UInt) = hash(s.text, h)

function Base.show(io::IO, r::RichTextRun)
    print(io, "RichTextRun (", repr(r.text), "  [")
    a = r.atts === nothing ? Pair{Symbol,Any}[] : sort!(collect(r.atts); by=first)
    return print(io, isempty(a) ? " " : join((repr(p) for p in a), ", "), "])")
end
function Base.show(io::IO, ::MIME"text/plain", s::RichTextString)
    println(io, "RichTextString: ", repr(s.text), " ")
    println(io, " containing ", length(s.runs), " run", length(s.runs) == 1 ? "" : "s", ":")
    println(io, " Run text                 Run attributes")
    print(io, " ", repeat('-', 91))
    for r in s.runs
        a = r.atts === nothing ? Pair{Symbol,Any}[] : sort!(collect(r.atts); by=first)
        attxt = "[" * (isempty(a) ? " " : join((repr(p) for p in a), ", ")) * "]"
        print(io, "\n ", rpad(repr(r.text), 24), " ", attxt)
    end
    return nothing
end
