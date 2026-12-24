# Makes `xlsx-api.txt`, the list of XLSX.jl's public names and their keywords that `test_parity.jl`
# compares this package with. Run it, in an environment with XLSX.jl, when XLSX.jl's API changes:
#     julia --project=<environment> test/data/xlsx-api.jl
# Needs Julia 1.11 or later, where `names` includes the names that are public but not exported.
using XLSX

include(joinpath(@__DIR__, "..", "api_keywords.jl"))

keywords = api_keywords(dirname(pathof(XLSX)))
open(joinpath(@__DIR__, "xlsx-api.txt"), "w") do io
    for (label, m) in ("XLSX" => XLSX, "Charts" => XLSX.Charts), n in sort!(names(m))
        n in (nameof(m), :load, :save) && continue
        kws = first(get(keywords, n, (Set{Symbol}(), false)))
        println(io, join([label; string(n); sort!(string.(collect(kws)))], ' '))
    end
end
