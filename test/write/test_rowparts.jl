# Where a row's cells are (src/write/rowparts.jl), for a patched save: the byte scanner finds the
# same places as XML.jl, on every test file and on rows written in unusual ways; and a save after an
# edit keeps what is between and around the cells.

using OpenDocumentSpreadsheets:
    _RowParts,
    _ScanFallback,
    _cursor_row_parts!,
    _file_text,
    _read_row_parts!,
    _scan_row_parts!

# What a `_RowParts` holds
function _row_places(p)
    parts = [(x.first, x.last, x.count) for x in p.parts]
    return (parts, p.first, p.last, p.tagend, p.selfclosing, p.default, p.repeated)
end

# Calls `f(ch)` with the cursor at each row element below `node`, those in groups too.
function _each_row(f, node)
    c = XML.Cursor(node)
    XML.next!(c)
    XML.for_each_child!(c) do ch
        XML.nodetype(ch) === XML.Element || return nothing
        t = XML.tag(ch)
        if t == "table:table-row"
            f(ch)
        elseif t in OpenDocumentSpreadsheets._ROW_CONTAINERS
            _each_row(f, XML.LazyNode(ch))
        end
        return XML.skip_element!(ch)
    end
    return nothing
end

@testset "scanner = XML.jl on every test file" begin
    files = String[]
    for (dir, _, names) in walkdir(DATA)
        occursin("output_files", dir) && continue
        append!(files, joinpath.(dir, filter(f -> endswith(f, r"\.(ods|fods|ots)"), names)))
    end
    nrows = 0
    nsame = 0
    for f in files
        xf = try
            openods(f; enable_cache=false)
        catch
            continue                             # encrypted, or damaged on purpose
        end
        for i in 1:sheetcount(xf)
            ws = xf[i]
            ws.entry === nothing && continue
            src = _file_text(ws)
            a = _RowParts()
            b = _RowParts()
            _each_row(ws.entry.node) do ch
                _cursor_row_parts!(a, src, ch)
                _scan_row_parts!(b, src, a.first)
                nrows += 1
                nsame += _row_places(a) == _row_places(b)
                return nothing
            end
        end
    end
    @test nrows > 1000
    @test nsame == nrows
end

# A sheet of `rows`, open for editing
function _rows_file(rows)
    return open_rw(
        "<table:table table:name=\"S\"><table:table-column table:number-columns-repeated=\"2\"/>$rows</table:table>",
    )
end
function open_rw(body)
    ns = join(
        [
            "xmlns:office=\"urn:oasis:names:tc:opendocument:xmlns:office:1.0\"",
            "xmlns:table=\"urn:oasis:names:tc:opendocument:xmlns:table:1.0\"",
            "xmlns:text=\"urn:oasis:names:tc:opendocument:xmlns:text:1.0\"",
            "xmlns:style=\"urn:oasis:names:tc:opendocument:xmlns:style:1.0\"",
            "xmlns:x=\"urn:x\"",
        ],
        " ",
    )
    path = tempname() * ".fods"
    write(
        path,
        """<?xml version="1.0" encoding="UTF-8"?>
<office:document $ns office:version="1.4" office:mimetype="application/vnd.oasis.opendocument.spreadsheet"><office:body><office:spreadsheet>$body</office:spreadsheet></office:body></office:document>""",
    )
    return openods(path; mode="rw")
end

# The saved text of a file
function _saved_text(xf)
    path = tempname() * ".fods"
    writeods(path, xf)
    return read(path, String)
end

const _ONE = "<table:table-cell office:value-type=\"float\" office:value=\"1\"><text:p>1</text:p></table:table-cell>"

@testset "unusual rows" begin
    for (row, counts) in [
        "<table:table-row/>" => Int[],
        "<table:table-row\n table:default-cell-style-name='a>b' />" => Int[],
        "<table:table-row></table:table-row >" => Int[],
        "<table:table-row table:number-rows-repeated=\"2\">$_ONE</table:table-row>" => [1],
        "<table:table-row><!-- <table:table-cell/> -->$_ONE<?pi <a> ?>\n $_ONE</table:table-row>" =>
            [1, 1],
        "<table:table-row><table:table-cell table:number-columns-repeated='3'/><x:other><table:table-cell/></x:other><table:covered-table-cell table:number-columns-repeated=\"2\"/></table:table-row>" =>
            [3, 0, 2],
        # counts that aren't: as the reader counts them
        "<table:table-row><table:table-cell table:number-columns-repeated=\"0\"/><table:table-cell table:number-columns-repeated=\"-4\"/><table:table-cell table:number-columns-repeated=\"\"/></table:table-row>" =>
            [1, 1, 1],
        # a table in a cell, and é and 😀 before the next cell
        "<table:table-row><table:table-cell><table:table><table:table-row>$_ONE$_ONE</table:table-row></table:table></table:table-cell>é😀$_ONE</table:table-row>" =>
            [1, 1],
    ]
        ws = _rows_file("<!-- é -->" * row * "\n" * row)[1]
        src = _file_text(ws)
        n = 0
        _each_row(ws.entry.node) do ch
            p = _RowParts()
            _cursor_row_parts!(p, src, ch)
            b = _RowParts()
            _scan_row_parts!(b, src, p.first)
            @test _row_places(p) == _row_places(b)
            @test [x.count for x in b.parts] == counts
            @test src[(b.first):(b.last)] == row
            n += 1
            return nothing
        end
        @test n == 2
    end
end

@testset "a row the scanner can't read" begin
    p = _RowParts()
    @test_throws _ScanFallback _scan_row_parts!(p, "<table:table-row><table:table-cell>", 1)
    @test_throws _ScanFallback _scan_row_parts!(
        p, "<table:table-row a></table:table-row>", 1
    )
    # with no known place to look from, XML.jl finds the row; the result is the same
    ws = _rows_file("<table:table-row>$_ONE<table:table-cell/></table:table-row>")[1]
    src = _file_text(ws)
    _each_row(ws.entry.node) do ch
        a = _row_places(_read_row_parts!(_RowParts(), src, ch, 0))
        @test a == _row_places(_read_row_parts!(_RowParts(), src, ch, a[2]))
        return nothing
    end
end

@testset "what is around the cells is kept" begin
    row(k) = "\n<!-- row $k --><table:table-row >\n  $_ONE<!-- a -->\n  $_ONE <?pi b?></table:table-row >"
    body = join(row.(1:4)) * "\n<!-- end -->"
    two = "office:value=\"2\"><text:p>2</text:p>"
    one = "office:value=\"1\"><text:p>1</text:p>"
    # two rows running, so that the second is found from the end of the first
    xf = _rows_file(body)
    xf[1]["B2"] = 2
    xf[1]["B3"] = 2
    saved = _saved_text(xf)
    edited = replace(
        row(2),
        r"(.*)office:value=\"1\"><text:p>1</text:p>"s => SubstitutionString("\\1" * two),
    )
    @test occursin(
        row(1) * edited * replace(edited, "row 2" => "row 3") * row(4) * "\n<!-- end -->",
        saved,
    )
    # the same with rows inserted above them
    xf = _rows_file(body)
    insertRows(xf[1], 1; count=2)
    xf[1]["B4"] = 2
    xf[1]["B5"] = 2
    saved = _saved_text(xf)
    @test occursin(
        edited * replace(edited, "row 2" => "row 3") * row(4) * "\n<!-- end -->", saved
    )
    @test count(one, saved) == 6
end
