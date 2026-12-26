# Runs the regression tests a patch adds, one block at a time, so that a
# run shows which fixes a build has.  Blocks are separated by two or more
# blank lines, as in tests/reg-tests-1e.R; each runs in a new environment.
#   Rscript run-blocks.R <file> [<tsv>]
# Prints PASS or FAIL and the first line of the block for each, writes
# them to <tsv> (block, first line, PASS or FAIL) if given, and exits
# with status 1 if any block fails.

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
for (i in seq_along(starts)) {
  code <- lines[starts[i]:ends[i]]
  res <- tryCatch({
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
