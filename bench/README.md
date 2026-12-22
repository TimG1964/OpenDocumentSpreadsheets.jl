# Benchmarks: OpenDocumentSpreadsheets against XLSX.jl

XLSX.jl 0.13.4's own benchmark fixtures and cases (its `bench/bench_worker.jl`). The `.xlsx` files are read by XLSX.jl, and LibreOffice's `.ods` conversions of them by OpenDocumentSpreadsheets.

```sh
bash bench/make_fixtures.sh                 # copies XLSX.jl's fixtures, converts them with LibreOffice
julia --project=bench -e 'using Pkg; Pkg.instantiate()'
julia --project=bench bench/run.jl bench/results/<name>.tsv
```

- **Fixtures:** `make_fixtures.sh` reads them from a read-only XLSX.jl checkout (`XLSX_BENCH_FIXTURES`, default `../../../XLSX-Cursor/XLSX.jl/bench/fixtures`). Both `fixtures/` folders are git-ignored.
- **Environment:** registered XLSX.jl 0.13.4 and this checkout of OpenDocumentSpreadsheets (`Pkg.develop(path="..")`).
- **Filters:** `BENCH_FIXTURES` and `BENCH_CASES` (comma-separated names) choose what runs; `BENCH_SECONDS` sets the time budget per case and package (default 10).
- **Output:** one TSV row per case, with fixture, case, both times, the ratio OpenDocumentSpreadsheets/XLSX.jl, and the allocations.

The results over time are summarised in the workspace's `records/benchmarks.md`.

`convert.jl` times saving a read file in the other container form (`.ods` → `.fods` and back) against saving it in its own form, with LibreOffice's `soffice --convert-to` of the same file for comparison when LibreOffice is installed: `julia --project=bench bench/convert.jl bench/results/<name>-convert.tsv`.

## Maintainability check

`maintainability.jl` counts a few things in `src/` and compares them with `maintainability_baseline.toml`, exiting with status 1 if any has risen. It is XLSX.jl's script, and lower is better for every count:

- `duplicated_lines`: lines in an 8-line block that also occurs elsewhere
- `bare_catch`, `something_wrong`, `asserts`: error handling that may hide or fail to explain errors (the `catch`es here all rethrow)
- `commented_out_code`: comments holding statements
- `inline_guards`: writability checks written out rather than through `_require_writable`
- `functions_over_100`, `largest_file_lines`: size

It needs only the standard library and takes a few seconds. Run it before committing, and store a new baseline when a count falls:

```sh
julia bench/maintainability.jl              # report
julia bench/maintainability.jl --update     # report and store the new baseline
```
