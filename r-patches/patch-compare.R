# Compares the builds of r-patch.yml: their steps, the new regression
# tests block by block, and the harness runs. Writes Markdown tables and
# fails unless
# - every patched build passed each step it ran;
# - every patched build passed every block;
# - each block failed on the unpatched builds BLOCK_FAILS names for it
#   and passed on the other unpatched builds;
# - no check passed unpatched and failed patched;
# - the harnesses on every patched build that runs them show no new
#   fingerprint and none of the drafts in FIXED.
#   Rscript patch-compare.R <dir> [<summary-file>]
# The environment gives PLATFORMS ("linux-x86_64 ... windows-aarch64"),
# BLOCK_FAILS ("1=aarch64,linux-ubsan 3=windows", say: a platform, or an
# architecture for every platform that ends in it, or "all", the default
# for a block not named), FIXED (draft numbers) and HARNESSES.

args <- commandArgs(trailingOnly = TRUE)
dir <- args[[1]]
summary_file <- if (length(args) >= 2 && nzchar(args[[2]])) args[[2]] else ""
words <- function(v, default = "") strsplit(trimws(Sys.getenv(v, default)), " +")[[1]]

platforms <- words("PLATFORMS")
fixed <- words("FIXED")
wanted <- words("HARNESSES")
variants <- c("unpatched", "patched")
builds <- as.vector(t(outer(platforms, variants, paste, sep = "-")))
stopifnot(length(platforms) > 0L)

fails_on <- local({
  spec <- words("BLOCK_FAILS")
  spec <- spec[nzchar(spec)]
  parts <- strsplit(spec, "=", fixed = TRUE)
  out <- list()
  for (p in parts) out[[p[[1]]]] <- strsplit(p[[2]], ",", fixed = TRUE)[[1]]
  out
})
expected_fail <- function(i) {
  s <- fails_on[[as.character(i)]]
  if (is.null(s) || "all" %in% s) return(platforms)
  hit <- vapply(platforms, function(p)
    p %in% s || any(endsWith(p, paste0("-", s))), NA)
  platforms[hit]
}

read_kv <- function(path) {
  if (!file.exists(path)) return(NULL)
  kv <- strsplit(readLines(path, warn = FALSE), "\t", fixed = TRUE)
  setNames(vapply(kv, function(z) if (length(z) > 1) z[[2]] else "", ""),
           vapply(kv, `[[`, "", 1))
}
status <- lapply(builds, function(b) read_kv(file.path(dir, sprintf("status-%s.tsv", b))))
names(status) <- builds
blocks <- lapply(builds, function(b) {
  f <- file.path(dir, sprintf("blocks-%s.tsv", b))
  if (!file.exists(f)) return(NULL)
  utils::read.delim(f, header = FALSE, quote = "", comment.char = "",
                    col.names = c("block", "first", "result"),
                    colClasses = "character")
})
names(blocks) <- builds

esc <- function(s) paste0("`", gsub("|", "\\|", s, fixed = TRUE), "`")
md_row <- function(...) paste0("| ", paste(..., sep = " | "), " |")
md_head <- function(first, cols)
  c(md_row(first, paste(cols, collapse = " | ")),
    md_row(paste(rep("---", length(cols) + 1), collapse = " | ")))

steps <- c("build", "newtest", "harness", "check")
out <- c("## Build and check steps", "",
         "check is `make check`, and `make check-all` on Windows.", "",
         md_head("Step", builds))
step_of <- function(b, s) {
  v <- status[[b]][s]
  if (is.null(status[[b]]) || is.na(v) || !nzchar(v)) "(not run)" else unname(v)
}
for (s in steps)
  out <- c(out, md_row(s, paste(vapply(builds, step_of, "", s = s), collapse = " | ")))

have <- Filter(Negate(is.null), blocks)
first_lines <- if (length(have)) have[[1]]$first else character()
result_of <- function(b, i)
  if (is.null(blocks[[b]]) || nrow(blocks[[b]]) < i) NA_character_ else blocks[[b]]$result[[i]]
out <- c(out, "", "## New test blocks", "",
         "Expected FAIL on the unpatched builds the block names (BLOCK_FAILS), PASS elsewhere.", "",
         md_head("Block", c("fails unpatched on", builds)))
for (i in seq_along(first_lines)) {
  vals <- vapply(builds, function(b) { r <- result_of(b, i); if (is.na(r)) "(not run)" else r }, "")
  out <- c(out, md_row(paste0(i, ": ", esc(sub("^## *", "", first_lines[[i]]))),
                       paste(c(paste(expected_fail(i), collapse = ", "), vals), collapse = " | ")))
}

## The harnesses
harness_rows <- list()
for (b in builds) {
  hdir <- file.path(dir, "harness", b)
  if (!dir.exists(hdir)) next
  for (h in list.dirs(hdir, full.names = FALSE, recursive = FALSE)) {
    sm <- if (file.exists(f <- file.path(hdir, h, "summary.md"))) readLines(f, warn = FALSE) else character()
    fp <- file.path(hdir, h, "fingerprints.tsv")
    fps <- if (file.exists(fp))
      utils::read.delim(fp, quote = "", comment.char = "", colClasses = "character",
                        na.strings = character())
    stats <- if (length(sm) >= 3) sm[[3]] else ""
    num <- function(re) {
      m <- regmatches(stats, regexpr(re, stats, perl = TRUE))
      if (length(m)) sub("[^0-9].*$", "", m) else "?"
    }
    issues <- if (is.null(fps) || !nrow(fps)) "none" else {
      lab <- ifelse(fps$status == "new", "NEW",
                    sub("^pedrobtz/r-(bugs|findings)", "r-findings", fps$issue))
      tab <- table(lab)
      paste(sprintf("%s (%d)", names(tab), as.integer(tab)), collapse = ", ")
    }
    harness_rows[[length(harness_rows) + 1L]] <- list(
      build = b, harness = h,
      verdict = if (length(sm)) sub(".*: ", "", sm[[1]]) else "(no summary)",
      executions = num("[0-9]+(?= executions)"),
      failing = num("[0-9]+(?= failing inputs)"),
      issues = issues, fps = fps, ran = length(sm) > 0)
  }
}
if (length(harness_rows)) {
  out <- c(out, "", "## Harnesses", "",
           "Fingerprints by r-findings draft, from `scripts/run.R <harness> <seconds> <seed>`.", "",
           md_row("build", "harness", "verdict", "executions", "failing inputs", "fingerprints"),
           md_row("---", "---", "---", "---", "---", "---"))
  for (r in harness_rows)
    out <- c(out, md_row(r$build, r$harness, r$verdict, r$executions, r$failing, r$issues))
}

## The gate
problems <- character()
patched <- grep("-patched$", builds, value = TRUE)
for (b in patched) for (s in steps) {
  v <- step_of(b, s)
  if (!v %in% c("success", "skipped"))
    problems <- c(problems, sprintf("%s: %s is %s", b, s, v))
}
for (i in seq_along(first_lines)) {
  fail_on <- expected_fail(i)
  for (p in platforms) {
    u <- result_of(paste0(p, "-unpatched"), i)
    want <- if (p %in% fail_on) "FAIL" else "PASS"
    if (!identical(u, want))
      problems <- c(problems, sprintf("block %d is %s on %s-unpatched, expected %s", i,
                                      if (is.na(u)) "not run" else u, p, want))
    r <- result_of(paste0(p, "-patched"), i)
    if (!identical(r, "PASS"))
      problems <- c(problems, sprintf("block %d is %s on %s-patched", i,
                                      if (is.na(r)) "not run" else r, p))
  }
}
if (!length(first_lines))
  problems <- c(problems, "no new test blocks were run")
for (p in platforms) {
  u <- step_of(paste0(p, "-unpatched"), "check")
  r <- step_of(paste0(p, "-patched"), "check")
  if (u == "success" && r != "success")
    problems <- c(problems, sprintf("%s: check passes unpatched only", p))
}
for (r in harness_rows) {
  if (!grepl("-patched$", r$build)) next
  if (!r$ran) {
    problems <- c(problems, sprintf("%s: %s did not run", r$build, r$harness))
    next
  }
  f <- r$fps
  if (is.null(f) || !nrow(f)) next
  for (j in seq_len(nrow(f))) {
    draft <- sub("^pedrobtz/r-(bugs|findings)#", "", f$issue[[j]])
    why <- if (f$status[[j]] == "new") "is new"
      else if (draft %in% fixed) sprintf("is r-findings#%s's", draft)
      else ""
    if (nzchar(why))
      problems <- c(problems, sprintf("%s: `%s` %s", r$build, f$fingerprint[[j]], why))
  }
}
for (b in patched) {
  if (step_of(b, "harness") == "skipped") next
  for (h in wanted)
    if (!any(vapply(harness_rows, function(r) r$build == b && r$harness == h, NA)))
      problems <- c(problems, sprintf("%s: no results from %s", b, h))
}

out <- c(out, "", "## Verdict", "",
         if (length(problems)) paste("-", problems)
         else "Every patched build passes every step and every new block, and its harnesses show none of the fixed drafts' fingerprints and no new one; each block fails on the unpatched builds where its bug shows, and only there.")
writeLines(out)
if (nzchar(summary_file)) write(out, summary_file, append = TRUE)
if (length(problems)) quit(status = 1)
