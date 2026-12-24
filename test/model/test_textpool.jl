# The text pool: cells as bits values, each sheet's text held once.
using Test, OpenDocumentSpreadsheets, Dates
using OpenDocumentSpreadsheets:
    TextPool,
    intern!,
    pooltext,
    NO_TEXT,
    CellRun,
    CellData,
    _cached_store,
    cell_data,
    _compact_pool!,
    _text_of,
    _formula_of,
    has_formula
const ODSX = OpenDocumentSpreadsheets

@testset "the pool" begin
    @test isbitstype(CellRun) && isbitstype(CellData)
    p = TextPool()
    @test intern!(p, nothing) == NO_TEXT && pooltext(p, NO_TEXT) === nothing
    a = intern!(p, "abc")
    @test intern!(p, "abc") == a &&
        intern!(p, SubString("xabcx", 2, 4)) == a &&
        length(p) == 1
    @test intern!(p, "") != a && pooltext(p, a) == "abc"
    # a SubString already held is found without being copied
    s = SubString("--abc--", 3, 5)
    intern!(p, s)
    @test (@allocated intern!(p, s)) == 0
    # a scratch pool adds every text
    q = TextPool(; dedup=false)
    @test intern!(q, "a") != intern!(q, "a") && length(q) == 2
end

@testset "equal text, equal cells" begin
    ods = newods("S")
    ws = ods["S"]
    for r in 1:3
        ws[r, 1] = "same"
    end
    s = _cached_store(ws)
    @test cell_data(s, 1, 1) === cell_data(s, 2, 1) === cell_data(s, 3, 1)
    @test length(s.pool) == 1
    @test ws[2, 1] === ws[3, 1]                 # the same String, shared
    # integers a Float64 holds keep no text; larger ones do
    ws[1, 2] = 42
    ws[2, 2] = Int64(2)^60       # Int64: a bare 2^60 is 0 on a 32-bit build
    @test cell_data(s, 1, 2).text == NO_TEXT &&
        _text_of(s.pool, cell_data(s, 2, 2)) == string(Int64(2)^60)
    @test ws[1, 2] === Int64(42) && ws[2, 2] === Int64(2)^60
end

@testset "reading: one copy of each text" begin
    dir = mktempdir()
    f = joinpath(dir, "rep.ods")
    writetable(f, (a=repeat(["x", "y"], 500), b=collect(1:1000)); overwrite=true)
    ods = readods(f)
    s = _cached_store(ods[1])
    @test length(s.pool) == 4                   # the headers "a" and "b", "x", "y"
    @test ods[1][2, 1] === ods[1][4, 1]
    # streaming: rows give their values, and a long sheet's pool rolls over
    n = 0
    openods(f; enable_cache=false) do o
        for r in eachrow(o[1])
            v = r[1]
            n += v isa String
        end
    end
    @test n == 1001
end

@testset "compaction keeps values and formulas" begin
    ods = newods("S")
    ws = ods["S"]
    N = 3000
    for r in 1:N
        ws[r, 1] = r
        ws[r, 2] = "t$(r % 7)"
        setFormula(ws, "C$r"; val="=A$r*2")
    end
    s = _cached_store(ws)
    before = (getdata(ws, "B10"), ODSX.getFormula(ws, "C10"))
    for _ in 1:3
        insertRows(ws, 1)                        # each rewrites every formula
    end
    @test length(s.pool) <= 2 * (N + 7) + 4096 + N
    @test (getdata(ws, "B13"), ODSX.getFormula(ws, "C13")) == ("t3", "=A13*2")
    deleteRows(ws, 1:3)
    @test (getdata(ws, "B10"), ODSX.getFormula(ws, "C10")) == before
    _compact_pool!(s)
    @test length(s.pool) == N + 7
    @test (getdata(ws, "B10"), ODSX.getFormula(ws, "C10")) == before
    # a copy has its own pool
    copysheet!(ws, "T")
    t = _cached_store(ods["T"])
    @test t.pool !== s.pool && ODSX.getFormula(ods["T"], "C10") == "=A10*2"
    # a sort moves formulas, keeping them
    setAutoFilter(ws, "A1:C$N"; sort=["A" => :descending])
    @test getdata(ws, "A2") == N && ODSX.getFormula(ws, "C2") == "=A2*2"
end

@testset "a row held across a compaction keeps its text" begin
    ods = newods("S")
    ws = ods["S"]
    ws[1, 1] = "old"
    ws[1, 1] = "new"             # "old" stays in the pool until a compaction
    ws[2, 1] = "keep"                               # a row with no formula: its runs are not rewritten
    for r in 3:5002
        setFormula(ws, "B$r"; val="=A$r*2")
    end
    row = collect(Iterators.take(eachrow(ws), 2))[2]
    insertRows(ws, 3)                               # compacts: "old" goes, the texts are renumbered
    @test _cached_store(ws).pool.base == 5002
    @test getdata(row, 1) == "keep" && ws["A2"] == "keep"
end

@testset "a read of distinct text stops looking it up" begin
    f = joinpath(mktempdir(), "uniq.ods")
    N = 6000
    writetable(
        f,
        (a=["u$i" for i in 1:N], b=[isodd(i) ? "odd" : "even" for i in 1:N]);
        overwrite=true,
    )
    ods = openods(f; mode="rw")
    ws = ods[1]
    s = _cached_store(ws)
    @test s.pool.dedup && !s.pool.indexed          # dedup again for edits; the table is rebuilt on the first one
    @test getdata(ws, "A100") == "u99" && getdata(ws, "B5000") == "odd"
    ws["A2"] = "u99"                                # an edit finds the text already held
    @test cell_data(s, 2, 1).text == cell_data(s, 100, 1).text && s.pool.indexed
    ws["C1"] = "new"
    setFont(ws, "A1:C$(N + 1)"; bold=true)        # a restyle merges runs of equal cells
    @test getdata(ws, "A2") == "u99" && getdata(ws, "C1") == "new"
    out = joinpath(mktempdir(), "out.ods")
    writeods(out, ods)
    back = readods(out)[1]
    @test back["A2"] == "u99" &&
        back["A3"] == "u2" &&
        back["B$(N + 1)"] == "even" &&
        back["C1"] == "new"
end

@testset "a table of distinct text is written without looking it up" begin
    N = 6000
    ods = newods("S")
    ws = ods["S"]
    writetable!(ws, (id=["u$i" for i in 1:N], n=1:N))
    p = _cached_store(ws).pool
    @test length(p) == N + 2 && p.dedup && !p.indexed        # dedup again for edits, the table rebuilt on the first
    @test ws["A2"] == "u1" && ws["A$(N + 1)"] == "u$N" && ws["B3"] === Int64(2)
    ws["C1"] = "u7"                                          # an edit finds the text already held
    @test p.indexed &&
        cell_data(_cached_store(ws), 1, 3).text == cell_data(_cached_store(ws), 8, 1).text
    # text that repeats, or a column of IDs among columns that repeat, is still held once each
    for t in (
        (a=[isodd(i) ? "odd" : "even" for i in 1:N],),
        (id=["u$i" for i in 1:N], a=fill("x", N), b=fill("y", N), c=fill("z", N)),
    )
        w = newods("S")["S"]
        writetable!(w, t)
        q = _cached_store(w).pool
        @test q.dedup &&
            q.indexed &&
            length(q) == length(Set(string.(Iterators.flatten(values(t))))) + length(t)
    end
    # a small table is not sampled for it
    w = newods("S")["S"]
    writetable!(w, (a=["u$i" for i in 1:100],))
    @test _cached_store(w).pool.indexed
    # the file written reads back
    f = joinpath(mktempdir(), "t.ods")
    writetable(
        f, (id=["u$i" for i in 1:N], d=[isodd(i) ? "u3" : "v" for i in 1:N]); overwrite=true
    )
    back = readods(f)[1]
    @test back["A2"] == "u1" &&
        back["A$(N + 1)"] == "u$N" &&
        back["B2"] == "u3" &&
        back["B3"] == "v"
end
