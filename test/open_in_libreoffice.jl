# Opens every workbook in a folder in LibreOffice, and lists those it can't open:
#
#     julia test/open_in_libreoffice.jl [FOLDER]
#
# FOLDER is where the tests save their files when `SAVE_FILES` is true (see runtests.jl). The files
# are read, not changed: LibreOffice converts each one to .xlsx in a temporary folder. It
# says nothing of a file it had to repair (one with a damaged zip); it opens or refuses a file. A file
# damaged on purpose is given first, to check that a refusal is noticed. Three LibreOffices share the
# files, each with a profile of its own; a file takes a second or two.
# LibreOffice is `ODS_SOFFICE`, or where it is usually installed.

const SOFFICE = get(ENV, "ODS_SOFFICE") do
    Sys.iswindows() ? raw"C:\Program Files\LibreOffice\program\soffice.com" : "soffice"
end
const BATCH = 25   # files LibreOffice is given at a time
const COPIES = 3   # LibreOffices running at once

file_url(path) = "file://" * (startswith(path, "/") ? "" : "/") *
                 replace(path, "\\" => "/", "%" => "%25", " " => "%20")

# Those of `files` LibreOffice made no converted file for. `copy` is which LibreOffice to use.
function refused(files, work, copy=1)
    out = mktempdir(work)
    cmd = `$SOFFICE -env:UserInstallation=$(file_url(joinpath(work, "profile$copy"))) --headless --norestore --convert-to xlsx --outdir $out $files`
    run(pipeline(ignorestatus(cmd); stdout=devnull, stderr=devnull))
    return filter(f -> !isfile(joinpath(out, first(splitext(basename(f))) * ".xlsx")), files)
end

function main(folder)
    types = (".ods", ".fods", ".ots")
    files = filter(f -> lowercase(splitext(f)[2]) in types, readdir(folder; join=true))
    isempty(files) && error("No workbooks in $folder")
    return mktempdir() do work
        bad = joinpath(work, "bad.ods")
        write(bad, first(read(files[1]), 300))
        refused([bad], work) == [bad] ||
            error("LibreOffice opened a damaged file: this check is not reliable here.")
        batches = collect(Iterators.partition(files, BATCH))
        failed = String[]
        asyncmap(1:COPIES) do copy
            for batch in batches[copy:COPIES:end]
                # one file can stop the rest of its batch: each one missing is tried on its own
                for f in refused(collect(batch), work, copy)
                    isempty(refused([f], work, copy)) || push!(failed, f)
                end
            end
        end
        foreach(f -> println("not opened: ", basename(f)), failed)
        println(length(files), " files, ", length(failed), " that LibreOffice can't open.")
        return isempty(failed)
    end
end

main(isempty(ARGS) ? joinpath(@__DIR__, "data", "output_files") : ARGS[1]) || exit(1)
