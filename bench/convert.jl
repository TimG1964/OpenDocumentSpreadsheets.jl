# Saving a file in the other container form (D-117): a read `.ods` saved as `.fods`, and the `.fods` saved as
# `.ods`, against the same file saved in its own form, on XLSX.jl's benchmark fixtures (bench/fixtures: run
# make_fixtures.sh first). LibreOffice's `soffice --convert-to` of the same file is timed once for comparison
# when ODS_SOFFICE (or LibreOffice's usual place) has it; it includes LibreOffice's start-up.
#
#   julia --project=bench bench/convert.jl [results.tsv]
#
# Each case opens the file with mode "rw" and saves it to a temporary file. The median of 3 runs (after a
# warm-up) is kept, with its allocation. BENCH_FIXTURES (comma-separated) chooses the fixtures.
using OpenDocumentSpreadsheets, Printf
const ODS = OpenDocumentSpreadsheets
const FIXTURES = joinpath(@__DIR__, "fixtures")
const OUT = isempty(ARGS) ? joinpath(@__DIR__, "results", "convert-latest.tsv") : ARGS[1]
const ONLY = haskey(ENV, "BENCH_FIXTURES") ? split(ENV["BENCH_FIXTURES"], ',') : nothing
const NAMES = ["small", "medium", "large", "multi_sheet", "xl_medium"]
const SOFFICE = get(ENV, "ODS_SOFFICE", Sys.iswindows() ? raw"C:\Program Files\LibreOffice\program\soffice.com" : something(Sys.which("soffice"), ""))

function measure(f, k = 3)
    f()
    ts = Float64[]; as = Int[]
    for _ in 1:k
        GC.gc()
        s = @timed f()
        push!(ts, s.time); push!(as, s.bytes)
    end
    i = sortperm(ts)[(k + 1) ÷ 2]
    return ts[i], as[i]
end

function soffice_time(src, fmt, dir)
    (isempty(SOFFICE) || !isfile(SOFFICE)) && return NaN
    prof = "file:///" * replace(joinpath(dir, "lo-profile"), "\\" => "/")
    run(pipeline(`$SOFFICE -env:UserInstallation=$prof --headless --norestore --convert-to $fmt --outdir $dir $src`; stdout = devnull, stderr = devnull))
    return @elapsed run(pipeline(`$SOFFICE -env:UserInstallation=$prof --headless --norestore --convert-to $fmt --outdir $dir $src`; stdout = devnull, stderr = devnull))
end

rows = String[]
dir = mktempdir()
for name in NAMES
    ONLY === nothing || name in ONLY || continue
    src = joinpath(FIXTURES, name * ".ods")
    isfile(src) || continue
    flat = joinpath(dir, name * ".fods")
    writeods(flat, openods(src; mode = "rw"); overwrite = true)
    for (case, from, to) in (("ods_to_ods", src, ".ods"), ("ods_to_fods", src, ".fods"),
                             ("fods_to_fods", flat, ".fods"), ("fods_to_ods", flat, ".ods"))
        dst = joinpath(dir, name * "-out" * to)
        t, a = measure(() -> writeods(dst, openods(from; mode = "rw"); overwrite = true))
        lo = case in ("ods_to_fods", "fods_to_ods") ? soffice_time(from, to[2:end], mkpath(joinpath(dir, "lo-" * case))) : NaN
        line = @sprintf("%-12s  %-14s  %9.1f ms  %8.1f MiB   soffice %s", name, case, 1000t, a / 2^20, isnan(lo) ? "-" : @sprintf("%.0f ms", 1000lo))
        println(line)
        push!(rows, join((name, case, @sprintf("%.2f", 1000t), @sprintf("%.1f", a / 2^20), isnan(lo) ? "" : @sprintf("%.0f", 1000lo)), '\t'))
    end
end
mkpath(dirname(OUT))
open(OUT, "w") do io
    println(io, join(("fixture", "case", "ods_ms", "ods_MiB", "soffice_ms"), '\t'))
    foreach(r -> println(io, r), rows)
end
println("written ", OUT)
