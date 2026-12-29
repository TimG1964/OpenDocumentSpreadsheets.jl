# The byte scanner: the same rows, columns, merges and array formulas as the XML.jl cursor walk, on
# every test file and on sheets written in each shape the scanner treats specially; the
# prefix read's walk to a sheet's end; batched table columns.
# Needs `fods`/`open_fods` from model/test_values.jl.

using OpenDocumentSpreadsheets:
    SheetReader,
    next_row!,
    RowData,
    _SCAN,
    _SCAN_CELL_FALLBACKS,
    _SheetFinder,
    _find_sheet_end!

# (rows, cols, merges, array formulas) of a sheet read with or without the scanner
function _sheet_read(ws, scan; kw...)
    r = SheetReader(
        ws.entry.node, OpenDocumentSpreadsheets.get_odsfile(ws).styles; scan, kw...
    )
    rows = RowData[]
    while (rd = next_row!(r)) !== nothing
        push!(rows, rd)
    end
    return rows, r.cols, r.merges, r.arrays
end
function _same_rows(a::RowData, b::RowData)
    return a.row == b.row &&
           a.count == b.count &&
           length(a.runs) == length(b.runs) &&
           all(
               x.col == y.col && x.count == y.count && x.data == y.data for
               (x, y) in zip(a.runs, b.runs)
           )
end
function _same_read(ws; kw...)
    a = _sheet_read(ws, true; kw...)
    b = _sheet_read(ws, false; kw...)
    return length(a[1]) == length(b[1]) &&
           all(_same_rows.(a[1], b[1])) &&
           a[2] == b[2] &&
           a[3] == b[3] &&
           a[4] == b[4]
end

@testset "scanner = cursor on every test file" begin
    # LibreOffice's own files (zipped and flat) and OpenDocumentSpreadsheets's; the shapes below cover the rest
    files = [
        joinpath(DATA, f) for f in readdir(DATA) if
        endswith(f, ".ods") || endswith(f, ".fods") || endswith(f, ".ots")
    ]
    @test length(files) >= 8
    n = 0
    for f in files
        xf = openods(f; enable_cache=false)
        for i in 1:sheetcount(xf)
            ws = xf[i]
            ws.entry === nothing && continue
            @test _same_read(ws)
            @test _same_read(ws; skip_before=3, stop_after=7)
            n += 1
        end
    end
    @test n > 50
end

_sheet(rows; cols="") = "<table:table table:name=\"S\">$cols$rows</table:table>"
function _cell(attrs, body="")
    return if isempty(body)
        "<table:table-cell $attrs/>"
    else
        "<table:table-cell $attrs>$body</table:table-cell>"
    end
end
_str(body) = _cell("office:value-type=\"string\"", body)

# the scanner's result, checked against the cursor walk; also returns the cell fallbacks it took
function _scan_check(body)
    ws = open_fods(body; cache=false)[1]
    before = _SCAN_CELL_FALLBACKS[]
    ok = _same_read(ws) && _same_read(ws; skip_before=2, stop_after=3)
    return ok, _SCAN_CELL_FALLBACKS[] - before
end

@testset "scanner shapes" begin
    row(cells...) = "<table:table-row>" * join(cells) * "</table:table-row>"
    float(x) =
        _cell("office:value-type=\"float\" office:value=\"$x\"", "<text:p>$x</text:p>")
    # plain shapes: no fallback
    for body in [
        _sheet(row(float(1), _str("<text:p>a</text:p>"), float(2.5))),
        _sheet(row(_str("<text:p>R&amp;D &#x41;&#66; &lt;x&gt;</text:p>"))),             # references
        _sheet(row(_str("<text:p>one</text:p><text:p/><text:h>three</text:h>"))),         # paragraphs
        _sheet(row(_str("<text:p> </text:p>"), _str("<text:p>  x  </text:p>"))),          # white space kept
        _sheet(row(_str("<text:p>a\r\nb</text:p>"), _str("<text:p>c\rd</text:p>"))),       # line ends
        _sheet(row(_cell("office:value-type='string' office:string-value='s&apos;v'"))),  # single quotes
        _sheet(
            row(
                _cell(
                    "table:formula=\"of:=IF([.A1]&lt;3;&quot;x&quot;;&quot;y&quot;)\" office:value-type=\"string\"",
                    "<text:p>x</text:p>",
                ),
            ),
        ),
        _sheet(
            row(
                _str(
                    "<office:annotation><text:p>note</text:p></office:annotation><text:p>v</text:p>",
                ),
            ),
        ),
        _sheet(row(_str("<!-- c --><text:p>v</text:p><?pi x?>"))),                         # comment, PI in a cell
        _sheet(
            "<table:table-header-rows>" *
            row(float(1)) *
            "</table:table-header-rows>" *
            "<table:table-row-group><table:table-rows>" *
            row(float(2)) *
            "</table:table-rows></table:table-row-group>";
            cols="<table:table-column-group><table:table-header-columns><table:table-column table:number-columns-repeated=\"2\"/></table:table-header-columns></table:table-column-group>",
        ),
        _sheet(
            "\n  " *
            replace(
                row(float(1), "\n    ", float(2)),
                "<table:table-cell" => "\n   <table:table-cell",
            ) *
            "\n",
        ),  # pretty-printed
        _sheet(
            row(
                _cell(
                    "table:number-columns-spanned=\"2\" table:number-rows-spanned=\"2\" office:value-type=\"float\" office:value=\"1\"",
                ),
                "<table:covered-table-cell office:value-type=\"float\" office:value=\"9\"/>",
            ) * row("<table:covered-table-cell table:number-columns-repeated=\"2\"/>"),
        ),
        _sheet(
            row(float(1)) *
            "<table:table-row table:number-rows-repeated=\"3\">" *
            float(2) *
            "</table:table-row>" *
            row(float(3)),
        ),
        _sheet(
            "<table:shapes><draw:frame><draw:text-box><text:p>x &gt; y</text:p></draw:text-box></draw:frame></table:shapes>" *
            row(float(1)),
        ),
        _sheet(
            row(
                _cell("office:value-type=\"boolean\" office:boolean-value=\"true\""),
                _cell(
                    "office:value-type=\"date\" office:date-value=\"2024-02-29T12:00:00\""
                ),
                _cell("office:value-type=\"time\" office:time-value=\"PT36H\""),
                _cell("office:value-type=\"percentage\" office:value=\"0.5\""),
                _cell(
                    "office:value-type=\"currency\" office:currency=\"EUR\" office:value=\"3\"",
                ),
                _cell(
                    "table:formula=\"of:=1/0\" office:value-type=\"float\" office:value=\"0\" calcext:value-type=\"error\"",
                    "<text:p>#DIV/0!</text:p>",
                ),
            ),
        ),
        "<table:table table:name=\"S\"/>",
        "<table:table table:name=\"S\"></table:table>",
        _sheet(row()) * _sheet(row(float(1))),
    ]
        ok, fb = _scan_check(body)
        @test ok
        @test fb == 0
    end
    # cells read by XML.jl: markup in a paragraph, CDATA, a normalized attribute
    for body in [
        _sheet(row(_str("<text:p>a<text:s text:c=\"2\"/>b</text:p>"), float(1))),
        _sheet(row(_str("<text:p>a<text:span>b</text:span></text:p>"))),
        _sheet(row(_str("<text:p><![CDATA[a<b]]></text:p>"))),
        _sheet(row(_str("<text:p>a<!-- c -->b</text:p>"))),
        _sheet(row(_cell("office:value-type=\"string\" office:string-value=\"a\tb\nc\""))),
    ]
        ok, fb = _scan_check(body)
        @test ok
        @test fb > 0
    end
    # rows the scanner leaves to the cursor walk from where it stopped
    for body in [
        _sheet(
            row(float(1)) *
            "<table:table-row table:number-rows-repeated=\"2\n\">" *
            float(2) *
            "</table:table-row>" *
            row(float(3)),
        ),
        _sheet(
            row(float(1)) * row(float(2));
            cols="<table:table-column table:number-columns-repeated=\"\t3\"/>",
        ),
        _sheet(
            row(
                _cell(
                    "table:number-columns-spanned=\"2\" office:value-type=\"float\" office:value=\"1\"",
                ),
            ) *
            "<table:table-row table:default-cell-style-name=\"a\nb\">" *
            float(2) *
            "</table:table-row>",
        ),
    ]
        ok, _ = _scan_check(body)
        @test ok
    end
    # values as XML.jl reports them
    xf = open_fods(
        _sheet(
            row(
                _str("<text:p>R&amp;D &#x41;</text:p>"),
                _str("<text:p>a<text:s text:c=\"2\"/>b</text:p>"),
                _cell("office:value-type=\"string\" office:string-value=\"a\tb\""),
            ) *
            "<table:table-row table:number-rows-repeated=\"2\n\">" *
            float(2) *
            "</table:table-row>",
        );
        cache=false,
    )
    @test xf[1]["A1"] == "R&D A" &&
        xf[1]["B1"] == "a  b" &&
        xf[1]["C1"] == "a b" &&
        xf[1]["A2"] == 2 &&
        xf[1]["A3"] == 2
    @test _SCAN[]
end

@testset "prefix read: the walk to a sheet's end" begin
    doc(sheets) = Vector{UInt8}(
        "<?xml version=\"1.0\"?><office:document-content><office:body><office:spreadsheet>" *
        sheets *
        "<table:named-expressions/></office:spreadsheet></office:body></office:document-content>",
    )
    t(name, inner) = "<table:table table:name=\"$name\">$inner</table:table>"
    rowc(x) = "<table:table-row><table:table-cell><text:p>$x</text:p></table:table-cell></table:table-row>"
    sub =
        "<table:table-row><table:table-cell><table:table table:is-sub-table=\"true\">" *
        rowc("in") *
        "</table:table></table:table-cell></table:table-row>"
    cases = [
        (t("A", rowc(1)) * t("B", rowc(2)), "A", "B"),
        (t("A", rowc(1)) * t("B", rowc(2)), 2, "named"),
        (t("A", sub * rowc(1)) * t("B", rowc(2)), "A", "B"),                          # a table in the sheet
        (t("A", "<!-- </table:table> -->" * rowc(1)) * t("B", rowc(2)), 1, "B"),      # a fake end in a comment
        (
            t(
                "A",
                "<table:table-row><table:table-cell><text:p><![CDATA[</table:table>]]></text:p></table:table-cell></table:table-row>",
            ) * t("B", ""),
            "A",
            "B",
        ),
        (t("A", "<?x </table:table> ?>" * rowc(1)) * t("B", rowc(2)), "A", "B"),
        ("<table:table table:name=\"A\"/>" * t("B", rowc(2)), "A", "B"),
        (t("A &amp; B", rowc(1)) * t("C", rowc(2)), "A & B", "C"),
    ]
    for (sheets, want, after) in cases
        data = doc(sheets)
        full = String(copy(data))
        endpos = nothing
        # fed whole, and fed in pieces split at every byte
        for step in (length(data), 1, 7)
            f = if want isa Integer
                _SheetFinder(nothing, want, 1, 0, 0, false)
            else
                _SheetFinder(want, 0, 1, 0, 0, false)
            end
            got = nothing
            for n in step:step:(length(data) + step - 1)
                got = _find_sheet_end!(f, data, min(n, length(data)))
                got === nothing || break
            end
            @test got !== nothing
            endpos === nothing ? (endpos = got) : @test(got == endpos)
        end
        pre = full[1:endpos]
        @test endswith(pre, "/>") || endswith(pre, "</table:table>")
        @test !occursin(after, pre)
        @test occursin(after, full[(endpos + 1):end])
    end
    # a sheet not found: nothing (the whole part is read)
    f = _SheetFinder("Z", 0, 1, 0, 0, false)
    d = doc(t("A", rowc(1)))
    @test _find_sheet_end!(f, d, length(d)) === nothing
end

@testset "readtable through the prefix, with a table in the sheet" begin
    # a sheet holding a sub-table, in a zipped package so that readtable reads a prefix
    body =
        _sheet(
            "<table:table-row>" *
            _str("<text:p>h</text:p>") *
            "</table:table-row>" *
            "<table:table-row>" *
            _cell(
                "office:value-type=\"float\" office:value=\"1\"",
                "<table:table table:name=\"inner\"><table:table-row>" *
                _str("<text:p>x</text:p>") *
                "</table:table-row></table:table>",
            ) *
            "</table:table-row><table:table-row>" *
            _cell("office:value-type=\"float\" office:value=\"2\"") *
            "</table:table-row>",
        ) *
        "<table:table table:name=\"T2\"><table:table-row>" *
        _str("<text:p>z</text:p>") *
        "</table:table-row></table:table>"
    content = replace(
        fods(body),
        "<office:document " => "<office:document-content ",
        "</office:document>" => "</office:document-content>",
    )
    p = OpenDocumentSpreadsheets.write_package(
        joinpath(mktempdir(), "sub.ods"),
        [OpenDocumentSpreadsheets.PackagePart("content.xml", content)],
    )
    @test isequal(readtable(p, "S").data, gettable(readods(p)["S"]).data)
    @test readtable(p, "S").data == [[1, 2]]
    @test readtable(p, "T2").column_labels == [:z]
end

@testset "gettable in batches = row by row" begin
    # more rows than a batch, columns that widen mid-batch and across batches
    n = 3 * OpenDocumentSpreadsheets.SheetCore._TABLE_BATCH + 17
    a = Any[i == 300 ? "s" : i for i in 1:n]
    b = Any[i % 2 == 0 ? 1.5 : (i == 600 ? missing : i) for i in 1:n]
    c = Any[i > 700 ? true : missing for i in 1:n]
    p = writetable(joinpath(mktempdir(), "b.ods"), [a, b, c], ["a", "b", "c"])
    t1 = readtable(p, 1)
    t2 = gettable(readods(p)[1])
    @test isequal(t1.data, t2.data) && eltype.(t1.data) == eltype.(t2.data)
    rows = collect(eachtablerow(readods(p)[1]))              # the row-by-row iterator
    @test all(isequal(t1.data[j][i], rows[i][j]) for i in 1:n, j in 1:3)
    @test isequal(t1.data[3][1], missing) && t1.data[3][n] === true
end

@testset "scanner = cursor on huge counts and spans" begin
    for body in (
        """<table:table table:name="S"><table:table-column table:number-columns-repeated="3000000000"/>
           <table:table-row table:number-rows-repeated="2"><table:table-cell table:number-columns-repeated="3"
           table:number-columns-spanned="2" office:value-type="float" office:value="1"/></table:table-row>
           <table:table-row><table:table-cell table:number-columns-spanned="99999999999" table:number-rows-spanned="3000000000"
           office:value-type="float" office:value="2"/><table:table-cell table:number-columns-repeated="-5" office:value-type="float" office:value="3"/></table:table-row>
           <table:table-row table:number-rows-repeated="3000000000"><table:table-cell/></table:table-row>
           <table:table-row><table:table-cell office:value-type="float" office:value="9"/></table:table-row></table:table>""",
        """<table:table table:name="S"><table:table-row table:number-rows-repeated="1048575"><table:table-cell/></table:table-row>
           <table:table-row><table:table-cell table:number-rows-spanned="2" office:value-type="float" office:value="1"/>
           <table:table-cell table:number-columns-spanned="2" office:value-type="float" office:value="1"/></table:table-row></table:table>""",
    )
        ws = open_fods(body)[1]
        @test _same_read(ws)
        rows, cols, merges = _sheet_read(ws, true)
        @test all(
            m -> m.stop.row_number <= OpenDocumentSpreadsheets.SheetCore.MAX_ROWS, merges
        )
    end
    # the last row's 2-row span passes the end: no merge; its 2-column span is a merge
    ws = open_fods(
        """<table:table table:name="S"><table:table-row table:number-rows-repeated="1048575"><table:table-cell/></table:table-row>
         <table:table-row><table:table-cell table:number-rows-spanned="2" office:value-type="float" office:value="1"/>
         <table:table-cell table:number-columns-spanned="2" office:value-type="float" office:value="1"/></table:table-row></table:table>""",
    )[1]
    @test _sheet_read(ws, true)[3] ==
        [OpenDocumentSpreadsheets.SheetCore.CellRange("B1048576:C1048576")]
end

@testset "formats read huge counts as the cells do (32-bit safe)" begin
    O = OpenDocumentSpreadsheets
    # counts past 2^31 (a 32-bit `Int` didn't parse them, and read 1) are cut to the sheet
    ws = open_fods(
        """<table:table table:name="S"><table:table-column table:number-columns-repeated="3000000000"/>
           <table:table-row table:number-rows-repeated="3000000000"><table:table-cell table:number-columns-repeated="99999999999"/></table:table-row></table:table>""",
    )[1]
    f = O.sheet_formats(ws)
    @test Int(f.cols[end].col) + Int(f.cols[end].count) - 1 == O.SheetCore.MAX_COLS
    @test isempty(f.rows) ||
        Int(f.rows[end].row) + Int(f.rows[end].count) - 1 == O.SheetCore.MAX_ROWS
end

@testset "one helper per job" begin
    O = OpenDocumentSpreadsheets
    # numbers in attributes: decimal, never an exponent; exact digits for whole numbers past 2^31
    @test O._decimal_text(1e-7) == "0.0000001" && O._decimal_text(-2.5e-5) == "-0.000025"
    @test O._decimal_text(3e9) == "3000000000" &&
        O._decimal_text(1e20) == "100000000000000000000"
    @test O._decimal_text(1 / 3) == "0.3333333333333333" &&
        O._decimal_text(1 / 3; digits=4) == "0.3333"
    @test O._decimal_text(-0.0) == "0" && O._decimal_text(12.50) == "12.5"
    @test O._decimal_text(1.23456789e20; digits=4) == "123456789000000000000"   # no rounding noise
    @test O._fmt_num(2.99999) == "3" && O._length_text(2.54 / 3) == "0.84666667cm"
    @test_throws ArgumentError O._decimal_text(Inf)
    # lengths: one reader, picas too
    @test O._length_pt("1pc") == 12 &&
        O._length_pt(" 2.54cm ") ≈ 72 &&
        O.Charts._pt("0.3cm") == 8.5 &&
        O.Charts._pt("x") === nothing
    # a start tag's attribute: the name whole, either quote, a `>` in a value, unescaped
    t = """<a x:b='1' b="it's &amp; &gt;" c="p>q"><b b="no"/></a>"""
    @test O._tag_attr(t, "b") == "it's & >" &&
        O._tag_attr(t, "x:b") == "1" &&
        O._tag_attr(t, "c") == "p>q"
    @test O._tag_attr(t, "d") === nothing && O._tag_attr("<a/>", "b") === nothing
    @test O._props_dict(""" fo:color="#ff0000" style:font-name='A&amp;B'""") ==
        Dict("fo:color" => "#ff0000", "style:font-name" => "A&B")
    # a conditional format's value is unescaped once: a literal `&lt;` stays `&lt;`
    @test O._cf_target(
        """<calcext:conditional-format calcext:target-range-address="S.A1:A2&amp;lt;"/>"""
    ) == "S.A1:A2&lt;"
    # namespaces: every declaration from the one table
    @test O._xmlns(("svg", "loext")) ==
        " xmlns:svg=\"$(O._URI_OF_PREFIX["svg"])\" xmlns:loext=\"$(O._URI_OF_PREFIX["loext"])\""
    @test O._styles_ns(O.StyleIndex(), "") == String[]
end

# The rows a reader gives with only `cols` wanted, against every column's: the same rows, the same
# cells in `cols`, and a cell with content in every row
function _same_columns(ws, cols; kw...)
    all_rows = _sheet_read(ws, true; kw...)[1]
    some = _sheet_read(ws, true; cols, kw...)[1]
    within(rd) =
        [x for x in rd.runs if x.col <= last(cols) && x.col + x.count > first(cols)]
    # (texts are numbered as they are read, so only the cells' kinds and bits compare)
    seen(rd) = [
        (x.col, x.count, x.data.kind, x.data.bits, x.data.style, x.data.flags) for
        x in within(rd)
    ]
    return length(all_rows) == length(some) && all(
        a.row == b.row && a.count == b.count && !isempty(b.runs) && seen(a) == seen(b) for
        (a, b) in zip(all_rows, some)
    )
end

# A table read's result, or its error's message
function _table_or_error(f)
    try
        t = f()
        return t.column_labels, t.data, eltype.(t.data)
    catch e
        e isa ODSError ||
            e isa OpenDocumentSpreadsheets.SheetCore.SpreadsheetError ||
            rethrow()
        return sprint(showerror, e)
    end
end

# Whether `ws` (uncached) and `cached`, the same sheet, give the same tables in `cols`, with every
# combination of the keywords that decide where a table starts and ends
function _same_tables(ws, cached, cols)
    for stop_in_empty_row in (true, false),
        keep_empty_rows in (true, false), header in (true, false),
        first_row in (nothing, 2)

        kw = (; stop_in_empty_row, keep_empty_rows, header, first_row)
        a = _table_or_error(() -> gettable(ws, cols; kw...))
        b = _table_or_error(() -> gettable(cached, cols; kw...))
        isequal(a, b) || return false
    end
    return true
end

@testset "some columns = the same columns of every cell, on every test file" begin
    n = 0
    for f in readdir(DATA; join=true)
        endswith(f, r"\.(ods|fods|ots)") || continue
        xf = openods(f; enable_cache=false)
        cached = openods(f)
        for i in 1:sheetcount(xf)
            xf[i].entry === nothing && continue
            for cols in (1:1, 2:3, 3:3, 5:9, 300:301)
                @test _same_columns(xf[i], cols)
            end
            @test _same_columns(xf[i], 2:3; skip_before=3, stop_after=7)
            for cols in ("A:B", "B:C", "C:C", "B2:D6")
                @test _same_tables(xf[i], cached[i], cols)
            end
            n += 1
        end
    end
    @test n > 50
end

@testset "some columns: shapes" begin
    row(cells...) = "<table:table-row>" * join(cells) * "</table:table-row>"
    float(x, attrs="") = _cell(
        "$attrs office:value-type=\"float\" office:value=\"$x\"", "<text:p>$x</text:p>"
    )
    gap(n) = "<table:table-cell table:number-columns-repeated=\"$n\"/>"
    inner = "<table:table>" * row(float(7), float(8)) * "</table:table>"
    sheets = [
        # rows with content only before, only after, and on neither side of B:C
        row(_str("<text:p>a</text:p>"), _str("<text:p>b</text:p>"), float(1)) *
        row(gap(1), float(2), float(3)) *
        row(float(4)) *
        row(gap(3), float(5), float(6)) *
        row(gap(4)) *
        row(gap(1), float(7), float(8)) *
        row(gap(5), _str("<text:p>end</text:p>")),
        # repeated cells that cross the columns' edges, and repeated rows
        row(
            float(1, "table:number-columns-repeated=\"2\""),
            float(2, "table:number-columns-repeated='4'"),
        ) *
        "<table:table-row table:number-rows-repeated=\"3\">$(float(9))</table:table-row>" *
        row(float(3, "table:number-columns-repeated=\"9\"")),
        # after the columns: a table in a cell, comments, CDATA and names that begin alike
        row(float(1), float(2), float(3), _cell("", inner), float(4)) *
        row(
            float(1),
            float(2),
            float(3),
            "<!-- </table:table-row> --><?pi </table:table-row> ?>",
            _str("<text:p><![CDATA[</table:table-row>]]></text:p>"),
        ) *
        "<table:table-rows>" *
        row(float(5), float(6), float(7)) *
        "</table:table-rows>" *
        "<table:table-row>$(float(1))$(float(2))$(float(3))$(float(4))</table:table-row >" *
        row(float(8), float(9)),
        # before the columns: a table in a cell, and merged cells
        row(_cell("", inner), float(2)) * row(
            float(1, "table:number-columns-spanned=\"3\""),
            "<table:covered-table-cell table:number-columns-repeated=\"2\"/>",
            float(4),
        ),
        # formulas without a result, and an odd count, which leaves the row to XML.jl
        row(_cell("table:formula=\"of:=1\""), gap(2), float(1)) * row(
            "<table:table-cell table:number-columns-repeated=\"2\n\"/>", float(3), float(4)
        ),
    ]
    for body in sheets
        ws = open_fods(_sheet(body); cache=false)[1]
        cached = open_fods(_sheet(body))[1]
        for cols in (1:1, 2:3, 3:3, 4:4, 2:9, 6:6, 40:50)
            @test _same_columns(ws, cols)
        end
        for cols in ("A:A", "B:C", "C:C", "D:F", "B1:C3", "B2:C7")
            @test _same_tables(ws, cached, cols)
        end
    end
    # a cell in another column whose number isn't one
    bad = _sheet(row(float(1), float(2), float("x")) * row(float(3), float(4)))
    ws = open_fods(bad; cache=false)[1]
    @test gettable(ws, "A:B"; header=false).data == [[1, 3], [2, 4]]
    # the same rows, from a file
    p = writetable(
        joinpath(mktempdir(), "c.ods"), (a=1:5, b=["x$i" for i in 1:5], c=(1:5) / 2)
    )
    @test readtable(p, 1, "B:B").data == [["x$i" for i in 1:5]]
    @test isequal(readtable(p, 1, "B:C").data, gettable(readods(p)[1], "B:C").data)
end
