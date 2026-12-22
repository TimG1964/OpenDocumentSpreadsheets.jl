# Tables: eachtablerow, gettable, readtable, readto and the Tables.jl interface, on the
# lo-tables fixture. Themes ported from XLSX.jl's tests/tables/tables.jl.

using Dates
using Tables: Tables
using OpenDocumentSpreadsheets: getcell

@testset "gettable (cache=$cache)" for cache in (true, false)
    xf = openods(joinpath(DATA, "lo-tables.ods"); enable_cache=cache)
    ws = xf["Table"]
    dt = gettable(ws)
    @test dt isa OpenDocumentSpreadsheets.DataTable
    @test Tables.columnnames(dt) == [:id, :name, :value, :day, :flag]
    @test Tables.getcolumn(dt, :id) == [1, 2, 3, 4]                 # stops at the empty row 7
    @test Tables.getcolumn(dt, :id) isa Vector{Int64}
    @test isequal(Tables.getcolumn(dt, :name), ["a", "b", missing, "d"])
    @test Tables.getcolumn(dt, :name) isa Vector{Union{Missing,String}}
    @test Tables.getcolumn(dt, :value) == [1.5, 2.5, 3, 4.25]
    @test Tables.getcolumn(dt, :value) isa Vector{Float64}           # Int and Float promote, as in XLSX.jl
    @test Tables.getcolumn(dt, :day) == Date(2024, 1, 1) .+ Day.(0:3)
    @test Tables.getcolumn(dt, :flag) == [true, false, true, false]
    @test sprint(show, dt) == "DataTable with 5 columns and 4 rows."

    # rows past the empty one
    dt2 = gettable(ws; stop_in_empty_row=false)
    @test Tables.getcolumn(dt2, :id) == [1, 2, 3, 4, 6, 7]
    dt3 = gettable(ws; stop_in_empty_row=false, keep_empty_rows=true)
    @test isequal(Tables.getcolumn(dt3, :id), [1, 2, 3, 4, missing, 6, 7])
    # columns, first row, labels
    dt4 = gettable(ws, "B:C")
    @test Tables.columnnames(dt4) == [:id, :name]
    dt5 = gettable(ws, "B:C"; first_row=3, header=false)
    @test Tables.columnnames(dt5) == [:B, :C] && Tables.getcolumn(dt5, :B) == [1, 2, 3, 4]
    dt6 = gettable(ws, "B:C"; column_labels=["n", "s"])
    @test Tables.columnnames(dt6) == [:n, :s] && Tables.getcolumn(dt6, :n) == [1, 2, 3, 4]
    dt7 = gettable(ws; first_row=3, header=false, stop_in_empty_row=false)
    @test Tables.getcolumn(dt7, 1) == [1, 2, 3, 4, 6, 7]
    @test_throws ODSError gettable(ws, "B:C"; column_labels=["only one"])
    # missing_strings, normalizenames, infer_eltypes
    dt8 = gettable(ws; missing_strings="b")
    @test isequal(Tables.getcolumn(dt8, :name), ["a", missing, missing, "d"])
    dt8b = gettable(ws; missing_strings=["a", "d"])
    @test isequal(Tables.getcolumn(dt8b, :name), [missing, "b", missing, missing])
    dt9 = gettable(ws, "B:D"; column_labels=["my id", "1st", "end"], normalizenames=true)
    @test Tables.columnnames(dt9) == [:my_id, :_1st, :_end]
    dt10 = gettable(ws; infer_eltypes=false)
    @test Tables.getcolumn(dt10, :id) isa Vector{Any}
    # stop_in_row_function: the row that stops is left out
    dt11 = gettable(ws; stop_in_row_function=r -> r[:id] == 3)
    @test Tables.getcolumn(dt11, :id) == [1, 2]
    # header labels from a non-string row, and an empty header cell
    dt12 = gettable(ws, "A:C"; first_row=3)
    @test Tables.columnnames(dt12) == [Symbol("#Empty"), Symbol("1"), :a]
    # a sheet without a table
    @test_throws ODSError gettable(xf["Formulas"], "G:H")
    @test_throws ODSError gettable(ws, "B:C"; first_row=50)
end

@testset "eachtablerow and Tables.jl rows" begin
    ws = readods(joinpath(DATA, "lo-tables.ods"))["Table"]
    rows = collect(eachtablerow(ws))
    @test length(rows) == 4
    r = rows[1]
    @test r isa OpenDocumentSpreadsheets.TableRow && row_number(r) == 1
    @test r[1] == 1 && r[:name] == "a" && r[:day] == Date(2024, 1, 1)
    @test isequal(collect(r), Any[1, "a", 1.5, Date(2024, 1, 1), true])
    @test eltype(collect(r)) == OpenDocumentSpreadsheets.SheetCore.CellConcreteType   # as XLSX.jl
    @test getdata(r, 1:2) isa Vector{OpenDocumentSpreadsheets.SheetCore.CellConcreteType} &&
        getdata(r, [3, 1]) == [1.5, 1]
    @test length(r) == 5
    @test_throws ODSError r[:nope]
    @test Tables.istable(eachtablerow(ws))
    @test Tables.columnnames(r) == [:id, :name, :value, :day, :flag]
    @test Tables.getcolumn(r, 2) == "a" && Tables.getcolumn(r, Int32(2)) == "a"
    ct = Tables.columntable(eachtablerow(ws))
    @test ct.id == [1, 2, 3, 4] && ct.id isa Vector{Int64}   # Int64 on 32-bit too
    @test isequal(ct.name, ["a", "b", missing, "d"])
    @test Tables.columns(eachtablerow(ws, "B:C")).id == [1, 2, 3, 4]
    @test length(collect(eachtablerow(ws, "B:F"; stop_in_empty_row=false))) == 6
end

@testset "readtable and readto" begin
    f = joinpath(DATA, "lo-tables.ods")
    dt = readtable(f, "Table")
    @test Tables.getcolumn(dt, :id) == [1, 2, 3, 4]
    @test Tables.columnnames(readtable(f, "Table", "B:C")) == [:id, :name]
    @test Tables.columnnames(readtable(f)) == [:id, :name, :value, :day, :flag]   # the first sheet
    @test Tables.getcolumn(readtable(f, 1; stop_in_empty_row=false), :id) ==
        [1, 2, 3, 4, 6, 7]
    @test Tables.getcolumn(readtable(f, "Table"; enable_cache=true), :id) == [1, 2, 3, 4]
    @test Tables.getcolumn(readtable(IOBuffer(read(f)), "Table"), :id) == [1, 2, 3, 4]
    @test Tables.getcolumn(
        readtable(joinpath(DATA, "lo-tables.fods"), "Names"; header=false), :A
    ) == ["n1", "n2"]
    @test readto(f, "Table", Tables.columntable).id == [1, 2, 3, 4]
    @test readto(f, Tables.columntable).name[1] == "a"
    @test readto(f, "Table", "B:C", Tables.columntable) |> keys == (:id, :name)
end

# Issue #14: two tables on one sheet, each read by its cell range. A cell range used to be read
# as its columns only, so both reads gave the first table.
@testset "readtable with a cell range (issue #14)" begin
    ods = newods("Summaries")
    ws = ods["Summaries"]
    for (c, h) in enumerate(("Team", "Quiz", "Place"))
        ws[1, c] = h
    end
    for r in 2:4
        ws[r, 1] = "team $r"
        ws[r, 2] = "q"
        ws[r, 3] = r
    end
    # row 5 empty
    for (c, h) in enumerate(("Quizzer", "Team", "Score"))
        ws[6, c] = h
    end
    for r in 7:21
        ws[r, 1] = "quizzer $r"
        ws[r, 2] = "t"
        ws[r, 3] = 10r
    end
    ws[22, 1] = "Total"
    ws[22, 2] = "-"
    ws[22, 3] = 0      # just past the second range
    f = joinpath(mktempdir(), "two-tables.ods")
    writeods(f, ods)

    for read_table in (
        (r; kw...) -> readtable(f, "Summaries", r; kw...),
        (r; kw...) -> gettable(readods(f)["Summaries"], r; kw...),
    )
        t1 = read_table("A1:C4")
        @test Tables.columnnames(t1) == [:Team, :Quiz, :Place]
        @test Tables.getcolumn(t1, :Place) == [2, 3, 4]
        t2 = read_table("A6:C21")
        @test Tables.columnnames(t2) == [:Quizzer, :Team, :Score]
        @test Tables.getcolumn(t2, :Score) == 10 .* (7:21)               # stops at row 21, not 22
        @test Tables.getcolumn(read_table("A6:C10"), :Score) == [70, 80, 90, 100]
        @test Tables.columnnames(read_table("B6:C21")) == [:Team, :Score]
        # the other keywords still apply inside the range
        t3 = read_table("A1:C8"; stop_in_empty_row=false, keep_empty_rows=true)
        @test length(Tables.getcolumn(t3, 1)) == 7 && ismissing(Tables.getcolumn(t3, 1)[4])
        @test Tables.getcolumn(
            read_table("A6:C21"; stop_in_row_function=r -> r[:Score] == 100), :Score
        ) == [70, 80, 90]
        @test Tables.getcolumn(read_table("A6:C21"; first_row=6), :Score) == 10 .* (7:21)
        @test_throws ODSError read_table("A6:C21"; first_row=7)
        # a column range is unchanged: the first table
        @test Tables.getcolumn(read_table("A:C"), :Place) == [2, 3, 4]
    end
    # a `CellRange` as well as its string
    cr = OpenDocumentSpreadsheets.CellRange("A6:C21")
    @test Tables.getcolumn(readtable(f, "Summaries", cr), :Score) == 10 .* (7:21)
    @test Tables.getcolumn(gettable(readods(f)["Summaries"], cr), :Score) == 10 .* (7:21)
    @test length(collect(eachtablerow(readods(f)["Summaries"], cr))) == 15
    @test readto(f, "Summaries", cr, Tables.columntable).Score == 10 .* (7:21)
    it = eachtablerow(readods(f)["Summaries"], "A6:C21")
    rows = collect(it)
    @test length(rows) == 15 && rows[end][:Score] == 210
    # a back end that builds the iterator without `last_row` (XLSX.jl's) reads with no row limit
    it7 = OpenDocumentSpreadsheets.SheetCore.TableRowIterator(
        it.itr, it.index, it.first_data_row, true, nothing, false, Set{String}()
    )
    @test length(collect(it7)) == 16 && collect(it7)[end][:Quizzer] == "Total"
end

# DataFrames, the most common sink and source (the docs' examples use it): to and from a file.
using DataFrames: DataFrames
@testset "DataFrames" begin
    f = joinpath(DATA, "lo-tables.ods")
    df = readto(f, "Table", DataFrames.DataFrame)
    @test df isa DataFrames.DataFrame && DataFrames.nrow(df) == 4
    @test names(df) == ["id", "name", "value", "day", "flag"]
    @test df.id == [1, 2, 3, 4] && df.id isa Vector{Int64}
    @test isequal(df.name, ["a", "b", missing, "d"])
    @test isequal(DataFrames.DataFrame(readtable(f, "Table")), df)
    @test names(readto(f, "Table", "B:C", DataFrames.DataFrame)) == ["id", "name"]

    out = joinpath(mktempdir(), "df.ods")
    writetable(out, "First" => df, "Second" => df[1:2, [:id, :day]])
    @test isequal(readto(out, "First", DataFrames.DataFrame), df)
    back = readto(out, "Second", DataFrames.DataFrame)
    @test back.id == [1, 2] && back.day == Date(2024, 1, 1) .+ Day.(0:1)

    ods = ODSFile(df)                      # a type as a sink, as CSV.read(file, ODSFile) uses it
    @test ods isa ODSFile && sheetnames(ods) == ["Sheet1"]
    @test isequal(DataFrames.DataFrame(gettable(ods[1])), df)
    out2 = joinpath(mktempdir(), "sink.ods")
    writeods(out2, ods)
    @test isequal(readto(out2, DataFrames.DataFrame), df)
end

@testset "ODSFile(table)" begin
    ods = ODSFile((id=[1, 2], name=["a", "b"]))
    ws = ods[1]
    @test ws["A1"] == "id" && ws["B1"] == "name"
    @test ws["A2"] === Int64(1) && ws["B3"] == "b"
    ws["C1"] = "more"                      # open for writing
    @test ws["C1"] == "more"
    @test_throws ODSError ODSFile(42)
    @test_throws ODSError ODSFile((id=Int[], name=String[]))
end

# CSV.read with ODSFile as its sink, on the iris data set (test/data/iris.csv, from XLSX.jl's tests). The docs' examples read it too (docs_env.jl).
using CSV: CSV
@testset "CSV.read(file, ODSFile)" begin
    ods = CSV.read(joinpath(DATA, "iris.csv"), ODSFile)
    @test ods isa ODSFile && sheetnames(ods) == ["Sheet1"]
    ws = ods[1]
    @test size(ws) == (151, 5)
    @test [ws[1, j] for j in 1:5] == ["sepal_length", "sepal_width", "petal_length", "petal_width", "species"]
    @test ws["A2"] == 5.1 && ws["E2"] == "setosa" && ws["E151"] == "virginica"
    out = joinpath(mktempdir(), "iris.ods")
    writeods(out, ods)
    @test isequal(
        readto(out, DataFrames.DataFrame),
        CSV.read(joinpath(DATA, "iris.csv"), DataFrames.DataFrame),
    )
end

@testset "transposed tables" begin
    f = newods("s")
    ws = f[1]
    ws["B2"] = Any["Category" "A" "B" "C"; "var 1" 10 20 30; "var 2" 1.5 missing 3]
    t = gettransposedtable(ws)
    @test t.column_labels == [:Category, Symbol("var 1"), Symbol("var 2")]
    @test t.data[1] == ["A", "B", "C"] &&
        t.data[2] == [10, 20, 30] &&
        t.data[2] isa Vector{Int64}
    @test isequal(t.data[3], [1.5, missing, 3.0])
    @test gettransposedtable(ws; normalizenames=true).column_labels ==
        [:Category, :var_1, :var_2]
    @test gettransposedtable(ws, "3:4").column_labels == [Symbol("var 1"), Symbol("var 2")]
    n = gettransposedtable(ws, "2:4"; first_column="C", header=false)
    @test n.column_labels == [:Col_1, :Col_2, :Col_3] && n.data[2] == [10, 20, 30]
    @test gettransposedtable(
        ws; first_column=3, header=false, column_labels=["a", "b", "c"]
    ).column_labels == [:a, :b, :c]
    io = IOBuffer()
    writeods(io, f)
    for args in ((), (1,), ("s",), ("s", "2:4"))
        r = readtransposedtable(IOBuffer(take!(copy(seekstart(io)))), args...)
        @test r.column_labels == t.column_labels && isequal(r.data, t.data)
    end
    for bad in ("2:9", "b:d")
        @test_throws ODSError gettransposedtable(ws, bad)
    end
    @test_throws ODSError gettransposedtable(ws; first_column=4.2)
    @test_throws ODSError gettransposedtable(ws; first_column=200)
    @test_throws ODSError gettransposedtable(ws; column_labels=["one"])
    @test_throws ODSError gettransposedtable(newods("s")[1])
    @test_throws ODSError readtransposedtable("no such file.ods")
end
