# Compares the outputs of rbugs4-probe.R across the Windows builds and
# with glibc R (the reference), the new regression tests block by block,
# and the harness runs, writes Markdown tables, and fails if a patched
# build does not pass, or a new test block passed on every unpatched
# Windows build.
#   Rscript rbugs4-compare.R <dir> <summary-file> [<gates>]
# <gates> says, per variant, which probes a build must share with glibc:
# "patched=format combined=all", say.  "all" is every probe and the
# %.17g and %a strings; "format" all but the parsed values (as.numeric()
# and the round trip); "parse" only the parsed values.  A bare "all" or
# "parse" is the gate of the variant "patched".  The variants are those
# in $VARIANTS ("unpatched patched" by default).
#
# What every patched or combined build must do: pass each step it ran
# (a combined build skips check-all), match glibc on its gate, pass every
# new test block, and, in the harnesses, show no new fingerprint and no
# fingerprint of r-findings#24, nor of r-findings#4 unless its side is "parse"
# and the build's gate is "format".  Each new test block must fail on at
# least one unpatched Windows build, or it may not test its bug, and
# pass on Linux, where R does not use trio.

args <- commandArgs(trailingOnly = TRUE)
dir <- args[[1]]
summary_file <- if (length(args) >= 2 && nzchar(args[[2]])) args[[2]] else ""
gate_spec <- if (length(args) >= 3 && nzchar(args[[3]])) args[[3]] else "all"

variants <- strsplit(trimws(Sys.getenv("VARIANTS", "unpatched patched")), " +")[[1]]
gates <- local({
  parts <- strsplit(strsplit(trimws(gate_spec), " +")[[1]], "=", fixed = TRUE)
  g <- character()
  for (p in parts) {
    if (length(p) == 1L) g[["patched"]] <- p[[1]] else g[[p[[1]]]] <- p[[2]]
  }
  stopifnot(all(g %in% c("all", "format", "parse")))
  g
})
gate_of <- function(build) {
  v <- sub("^[^-]+-", "", build)
  if (v %in% names(gates)) gates[[v]] else "all"
}

archs <- c("x86_64", "aarch64")
builds <- as.vector(t(outer(archs, variants, paste, sep = "-")))
ref <- "linux-glibc"
labels <- c(builds, ref)
own <- c("R.version.string", "svn rev", "sizeof.longdouble")
linux <- c("linux-unpatched", "linux-patched")
checked <- c(builds, linux)
is_fixed <- function(b) !grepl("-unpatched$", b)

read_kv <- function(path) {
  if (!file.exists(path)) return(NULL)
  lines <- readLines(path, warn = FALSE)
  kv <- strsplit(lines, "\t", fixed = TRUE)
  setNames(vapply(kv, function(z) if (length(z) > 1) z[[2]] else "", ""),
           vapply(kv, `[[`, "", 1))
}
read_lines <- function(path) if (file.exists(path)) readLines(path) else NULL

probes <- lapply(labels, function(l)
  read_kv(file.path(dir, sprintf("probes-%s.tsv", l))))
names(probes) <- labels
status <- lapply(checked, function(l)
  read_kv(file.path(dir, sprintf("status-%s.tsv", l))))
names(status) <- checked
strings <- function(prefix) {
  s <- lapply(labels, function(l)
    read_lines(file.path(dir, sprintf("%s-%s.txt", prefix, l))))
  names(s) <- labels
  vapply(labels, function(l) {
    if (is.null(s[[l]]) || is.null(s[[ref]]) ||
        length(s[[l]]) != length(s[[ref]])) return(NA_integer_)
    sum(s[[l]] != s[[ref]])
  }, 0L)
}
g17_diff <- strings("g17")
ha_diff <- strings("ha")

rows <- names(probes[[ref]])
cell <- function(l, r) {
  v <- probes[[l]][r]
  if (is.null(v) || is.na(v)) return("(missing)")
  v
}
esc <- function(s) {
  s <- ifelse(nchar(s) > 60, paste0(substr(s, 1, 40), "...(", nchar(s), " chars)"), s)
  paste0("`", gsub("|", "\\|", s, fixed = TRUE), "`")
}
md_row <- function(...) paste0("| ", paste(..., sep = " | "), " |")
md_head <- function(first, cols)
  c(md_row(first, paste(cols, collapse = " | ")),
    md_row(paste(rep("---", length(cols) + 1), collapse = " | ")))
count <- function(x) ifelse(is.na(x), "(missing)", as.character(x))

out <- c("## Probes", "",
         "Parsed values are the bytes of the double, most significant first.",
         "Long strings are cut here, but compared whole.", "",
         md_head("Probe", labels))
for (r in rows) {
  vals <- vapply(labels, cell, "", r = r)
  out <- c(out, md_row(esc(r), paste(esc(vals), collapse = " | ")))
}
out <- c(out,
  md_row("%.17g strings that differ from glibc (of 100000)",
         paste(count(g17_diff), collapse = " | ")),
  md_row(sprintf("%%a strings that differ from glibc (of %s)",
                 length(read_lines(file.path(dir, sprintf("ha-%s.txt", ref))))),
         paste(count(ha_diff), collapse = " | ")))

steps <- c("build", "probe", "newtest", "harness", "check-all")
out <- c(out, "", "## Build and check steps", "",
         "On Linux, check-all is `make check`.", "",
         md_head("Step", checked))
for (s in steps) {
  vals <- vapply(checked, function(b) {
    v <- status[[b]][s]
    if (is.null(v) || is.na(v) || !nzchar(v)) "(not run)" else v
  }, "")
  out <- c(out, md_row(s, paste(vals, collapse = " | ")))
}

## The new tests, block by block
blocks <- lapply(checked, function(b) {
  f <- file.path(dir, sprintf("blocks-%s.tsv", b))
  if (!file.exists(f)) return(NULL)
  utils::read.delim(f, header = FALSE, quote = "", comment.char = "",
                    col.names = c("block", "first", "result"),
                    colClasses = "character")
})
names(blocks) <- checked
have <- Filter(Negate(is.null), blocks)
first_lines <- if (length(have)) have[[1]]$first else character()
out <- c(out, "", "## New test blocks", "",
         "FAIL is expected unpatched on Windows, where the bug is.", "",
         md_head("Block", checked))
for (i in seq_along(first_lines)) {
  vals <- vapply(checked, function(b) {
    if (is.null(blocks[[b]]) || nrow(blocks[[b]]) < i) "(not run)"
    else blocks[[b]]$result[[i]]
  }, "")
  out <- c(out, md_row(paste0(i, ": ", esc(sub("^## *", "", first_lines[[i]]))),
                       paste(vals, collapse = " | ")))
}

## The harnesses
harness_rows <- list()
for (b in builds) {
  hdir <- file.path(dir, "harness", b)
  if (!dir.exists(hdir)) next
  # one directory per harness; oracle.tsv sits beside them
  for (h in list.dirs(hdir, full.names = FALSE, recursive = FALSE)) {
    sm <- read_lines(file.path(hdir, h, "summary.md"))
    fp <- file.path(hdir, h, "fingerprints.tsv")
    fps <- if (file.exists(fp))
      utils::read.delim(fp, quote = "", comment.char = "", colClasses = "character",
                        na.strings = character())
    else NULL
    head <- if (length(sm)) sm[[1]] else "(no summary)"
    stats <- if (length(sm) >= 3) sm[[3]] else ""
    num <- function(re) {
      m <- regmatches(stats, regexpr(re, stats, perl = TRUE))
      if (length(m)) sub("[^0-9].*$", "", m) else "?"
    }
    issues <- if (is.null(fps) || !nrow(fps)) "none" else {
      lab <- ifelse(fps$status == "new", "NEW", sub("^pedrobtz/r-(bugs|findings)", "r-findings", fps$issue))
      tab <- table(lab)
      paste(sprintf("%s (%d)", names(tab), as.integer(tab)), collapse = ", ")
    }
    harness_rows[[length(harness_rows) + 1L]] <- list(
      build = b, harness = h, verdict = sub(".*: ", "", head),
      executions = num("[0-9]+(?= executions)"),
      failing = num("[0-9]+(?= failing inputs)"),
      issues = issues, fps = fps, ran = length(sm) > 0)
  }
}
if (length(harness_rows)) {
  out <- c(out, "", "## Harnesses", "",
           "Fingerprints by r-findings draft, from `scripts/run.R <harness> 120 20261226`.", "",
           md_row("build", "harness", "verdict", "executions", "failing inputs",
                  "fingerprints"),
           md_row("---", "---", "---", "---", "---", "---"))
  for (r in harness_rows)
    out <- c(out, md_row(r$build, r$harness, r$verdict, r$executions, r$failing,
                         r$issues))
}

## The gate
problems <- character()
gated_rows <- function(gate) {
  g <- setdiff(rows, c(own, grep("^\\[(info|time)\\]", rows, value = TRUE)))
  parse <- grepl("^as[.]numeric[(]|^round-trip", g)
  switch(gate, all = g, format = g[!parse], parse = g[grepl("^as[.]numeric[(]", g)])
}
for (b in Filter(is_fixed, checked)) {
  combined <- grepl("-combined$", b)
  for (s in steps) {
    v <- status[[b]][s]
    if (s == "harness" || (s == "check-all" && combined)) next
    if (is.null(v) || is.na(v) || v != "success")
      problems <- c(problems, sprintf("%s: %s is %s", b, s,
                                      if (is.null(v) || is.na(v)) "missing" else v))
  }
  if (!b %in% builds) next # no probes
  gate <- gate_of(b)
  for (r in gated_rows(gate)) {
    if (!identical(unname(cell(b, r)), unname(cell(ref, r))))
      problems <- c(problems, sprintf("%s: %s is %s, glibc gives %s",
                                      b, r, esc(cell(b, r)), esc(cell(ref, r))))
  }
  if (gate %in% c("all", "format")) {
    if (is.na(g17_diff[[b]]) || g17_diff[[b]] != 0)
      problems <- c(problems, sprintf("%s: %s %%.17g strings differ from glibc",
                                      b, count(g17_diff[[b]])))
    if (is.na(ha_diff[[b]]) || ha_diff[[b]] != 0)
      problems <- c(problems, sprintf("%s: %s %%a strings differ from glibc",
                                      b, count(ha_diff[[b]])))
  }
}
## Each block: passes where fixed and on Linux, fails on some unpatched
## Windows build.
for (i in seq_along(first_lines)) {
  res <- vapply(checked, function(b)
    if (is.null(blocks[[b]]) || nrow(blocks[[b]]) < i) NA_character_
    else blocks[[b]]$result[[i]], "")
  must_pass <- c(Filter(is_fixed, checked), "linux-unpatched")
  bad <- must_pass[is.na(res[must_pass]) | res[must_pass] != "PASS"]
  if (length(bad))
    problems <- c(problems, sprintf("block %d fails or did not run on %s", i,
                                    paste(bad, collapse = ", ")))
  win_unpatched <- intersect(paste0(archs, "-unpatched"), checked)
  if (!any(res[win_unpatched] %in% "FAIL"))
    problems <- c(problems, sprintf("block %d passes on every unpatched Windows build", i))
}
if (!length(first_lines))
  problems <- c(problems, "no new test blocks were run")
## A check that fails patched but passes unpatched is a regression.
for (a in c(archs, "linux")) {
  u <- status[[paste0(a, "-unpatched")]]["check-all"]
  p <- status[[paste0(a, "-patched")]]["check-all"]
  if (isTRUE(u == "success") && !isTRUE(p == "success"))
    problems <- c(problems, sprintf("%s: check-all passes unpatched only", a))
}
## Harnesses on the fixed Windows builds
for (r in harness_rows) {
  if (!is_fixed(r$build)) next
  if (!r$ran) {
    problems <- c(problems, sprintf("%s: %s did not run", r$build, r$harness))
    next
  }
  f <- r$fps
  if (is.null(f) || !nrow(f)) next
  for (j in seq_len(nrow(f))) {
    # the drafts' repository was pedrobtz/r-bugs, now pedrobtz/r-findings
    draft <- sub("^pedrobtz/r-(bugs|findings)#", "", f$issue[[j]])
    why <- if (f$status[[j]] == "new") "is new"
      else if (draft == "24") "is r-findings#24's"
      else if (draft == "4" &&
               !(gate_of(r$build) == "format" && grepl(": parse: ", f$fingerprint[[j]])))
        "is r-findings#4's"
      else ""
    if (nzchar(why))
      problems <- c(problems, sprintf("%s: `%s` %s", r$build, f$fingerprint[[j]], why))
  }
}
wanted <- strsplit(trimws(Sys.getenv("HARNESSES", "")), " +")[[1]]
for (b in Filter(is_fixed, builds)) for (h in wanted) {
  if (!any(vapply(harness_rows, function(r) r$build == b && r$harness == h, NA)))
    problems <- c(problems, sprintf("%s: no results from %s", b, h))
}

out <- c(out, "", "## Verdict", "",
         if (length(problems)) paste("-", problems)
         else "Every patched build passes every step, matches glibc on its gate, passes every new block, and the harnesses show none of the fixed bugs; every block fails on an unpatched Windows build.")
writeLines(out)
if (nzchar(summary_file)) write(out, summary_file, append = TRUE)
if (length(problems)) quit(status = 1)
