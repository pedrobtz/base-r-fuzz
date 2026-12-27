# Runs the regression tests a patch adds, one block at a time, so that a
# run shows which fixes a build has.  Blocks are separated by two or more
# blank lines, as in tests/reg-tests-1e.R; each runs in a new environment.
#   Rscript run-blocks.R <file> [<tsv>]
# Prints PASS or FAIL and the first line of the block for each, writes
# them to <tsv> (block, first line, PASS or FAIL) if given, and exits
# with status 1 if any block fails.
# With RUN_BLOCKS_APART=1 each block runs in a process of its own (this
# R's Rscript), and fails if that exits with an error or writes a
# sanitizer's "runtime error:" (UBSan) to stderr: so undefined behaviour
# that gives the right value by chance fails too.

args <- commandArgs(trailingOnly = TRUE)
lines <- readLines(args[[1]], warn = FALSE)
blank <- !nzchar(trimws(lines))
## a block starts at the first non-blank line, and at each that follows
## two blank lines
nb <- which(!blank)
after2 <- vapply(nb, function(i) i > 2L && blank[i - 1L] && blank[i - 2L], NA)
starts <- nb[after2 | seq_along(nb) == 1L]
ends <- c(starts[-1L] - 1L, length(lines))
failed <- 0L
result <- character(length(starts))
apart <- identical(Sys.getenv("RUN_BLOCKS_APART"), "1")
run_apart <- function(code) {
  f <- tempfile(fileext = ".R")
  e <- tempfile(fileext = ".err")
  writeLines(code, f)
  status <- system2(file.path(R.home("bin"), "Rscript"), shQuote(f),
                    stdout = "", stderr = e)
  err <- readLines(e, warn = FALSE)
  writeLines(err, stderr())
  ub <- grep("runtime error:", err, value = TRUE, fixed = TRUE)
  if (length(ub)) paste("FAIL:", ub[[1L]])
  else if (status != 0L) paste("FAIL: exit status", status, tail(c("", err), 1L))
  else "PASS"
}
for (i in seq_along(starts)) {
  code <- lines[starts[i]:ends[i]]
  res <- if (apart) run_apart(code) else tryCatch({
    eval(parse(text = code), envir = new.env())
    "PASS"
  }, error = function(e) paste("FAIL:", conditionMessage(e)))
  if (res != "PASS") failed <- failed + 1L
  result[i] <- if (res == "PASS") "PASS" else "FAIL"
  cat(sprintf("block %d, %s\n  %s\n", i, code[[1L]], substr(res, 1L, 200L)))
}
cat(sprintf("%d of %d blocks failed\n", failed, length(starts)))
if (length(args) >= 2)
  writeLines(sprintf("%d\t%s\t%s", seq_along(starts),
                     gsub("\t", " ", lines[starts]), result), args[[2]])
if (failed) quit(status = 1L)
