# The keywords of a package's functions, from its source: `function name => (keywords, whether it
# also takes any others as `kw...`)`. For `test_parity.jl`, and for `data/xlsx-api.jl`, which makes
# the list it reads. Only what is written out counts, not methods made with `@eval`.

function api_keywords(src::AbstractString)
    out = Dict{Symbol,Tuple{Set{Symbol},Bool}}()
    for (dir, _, files) in walkdir(src), f in files
        endswith(f, ".jl") || continue
        text = read(joinpath(dir, f), String)
        i = firstindex(text)
        while i <= lastindex(text)
            ex, i = Meta.parse(text, i)
            _keywords!(out, ex)
        end
    end
    return out
end

function _keywords!(out, ex)
    ex isa Expr || return nothing
    if ex.head in (:function, :(=)) && ex.args[1] isa Expr
        sig = ex.args[1]
        while sig isa Expr && sig.head in (:(::), :where)
            sig = sig.args[1]
        end
        if sig isa Expr && sig.head === :call && sig.args[1] isa Symbol
            _signature!(out, sig)
            return nothing
        end
    end
    ex.head in (:block, :toplevel, :module, :macrocall) &&
        foreach(a -> _keywords!(out, a), ex.args)
    return nothing
end

function _signature!(out, sig)
    known, more = get(out, sig.args[1], (Set{Symbol}(), false))
    for p in sig.args
        p isa Expr && p.head === :parameters || continue
        for k in p.args
            k isa Expr && k.head === :... && (more=true; continue)
            while k isa Expr
                k = k.args[1]
            end
            push!(known, k)
        end
    end
    out[sig.args[1]] = (known, more)
    return nothing
end
