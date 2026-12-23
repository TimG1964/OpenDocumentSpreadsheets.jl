# The shared core (src/core) is the same, byte for byte, as the copy in XLSX.jl. Checked only when
# both packages are checked out side by side.
@testset "the shared core is the same as XLSX.jl's" begin
    core = joinpath(pkgdir(OpenDocumentSpreadsheets), "src", "core")
    other = joinpath(dirname(pkgdir(OpenDocumentSpreadsheets)), "XLSX.jl", "src", "core")
    core_files(dir) = sort!([
        replace(relpath(joinpath(root, f), dir), '\\' => '/') for
        (root, _, files) in walkdir(dir) for f in files
    ])
    @test "SheetCore.jl" in core_files(core)
    if isdir(other)
        @test core_files(core) == core_files(other)
        for f in intersect(core_files(core), core_files(other))
            # a difference: change both copies together (or check out matching branches)
            @test (f, read(joinpath(core, f)) == read(joinpath(other, f))) == (f, true)
        end
    end
end
