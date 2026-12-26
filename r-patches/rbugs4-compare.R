# Compares the outputs of rbugs4-probe.R across the Windows builds and
# with glibc R (the reference), writes Markdown tables, and fails if a
# patched build (Windows or Linux) did not pass everything, or does not
# match glibc on the gated probes, or if an unpatched build passed the
# patch's new tests.
#   Rscript rbugs4-compare.R <dir> <summary-file> [all|parse]
# "all" gates every probe and the %.17g strings (r-bugs#4's trio patch);
# "parse" only the parsed values, as.numeric(...).

args <- commandArgs(trailingOnly = TRUE)
dir <- args[[1]]
summary_file <- if (length(args) >= 2 && nzchar(args[[2]])) args[[2]] else ""
gate <- if (length(args) >= 3 && nzchar(args[[3]])) args[[3]] else "all"
stopifnot(gate %in% c("all", "parse"))

builds <- c("x86_64-unpatched", "x86_64-patched",
            "aarch64-unpatched", "aarch64-patched")
ref <- "linux-glibc"
labels <- c(builds, ref)
own <- c("R.version.string", "svn rev", "sizeof.longdouble")

read_kv <- function(path) {
  if (!file.exists(path)) return(NULL)
  lines <- readLines(path, warn = FALSE)
  kv <- strsplit(lines, "\t", fixed = TRUE)
  setNames(vapply(kv, function(z) if (length(z) > 1) z[[2]] else "", ""),
           vapply(kv, `[[`, "", 1))
}

probes <- lapply(labels, function(l)
  read_kv(file.path(dir, sprintf("probes-%s.tsv", l))))
names(probes) <- labels
## the Linux leg has steps but no probes
checked <- c(builds, "linux-unpatched", "linux-patched")
status <- lapply(checked, function(l)
  read_kv(file.path(dir, sprintf("status-%s.tsv", l))))
names(status) <- checked
g17 <- lapply(labels, function(l) {
  f <- file.path(dir, sprintf("g17-%s.txt", l))
  if (file.exists(f)) readLines(f) else NULL
})
names(g17) <- labels

rows <- names(probes[[ref]])
cell <- function(l, r) {
  v <- probes[[l]][r]
  if (is.null(v) || is.na(v)) return("(missing)")
  v
}
g17_diff <- vapply(labels, function(l) {
  if (is.null(g17[[l]]) || is.null(g17[[ref]])) return(NA_integer_)
  sum(g17[[l]] != g17[[ref]])
}, 0L)

esc <- function(s) paste0("`", gsub("|", "\\|", s, fixed = TRUE), "`")
md_row <- function(...) paste0("| ", paste(..., sep = " | "), " |")
out <- c("## r-bugs#4 patch on Windows: probes", "",
         md_row("Probe", paste(labels, collapse = " | ")),
         md_row(paste(rep("---", length(labels) + 1), collapse = " | ")))
## Rows marked [info] are shown but not gated.  Parsed values are shown
## as the bytes of the double, most significant first.
for (r in rows) {
  vals <- vapply(labels, cell, "", r = r)
  out <- c(out, md_row(esc(r), paste(esc(vals), collapse = " | ")))
}
out <- c(out, md_row("%.17g strings that differ from glibc (of 100000)",
                     paste(ifelse(is.na(g17_diff), "(missing)",
                                  as.character(g17_diff)),
                           collapse = " | ")))

steps <- c("build", "probe", "newtest", "check-all")
out <- c(out, "", "## Build and check steps", "",
         "On Linux, check-all is `make check`.", "",
         md_row("Step", paste(checked, collapse = " | ")),
         md_row(paste(rep("---", length(checked) + 1), collapse = " | ")))
for (s in steps) {
  vals <- vapply(checked, function(b) {
    v <- status[[b]][s]
    if (is.null(v) || is.na(v) || !nzchar(v)) "(not run)" else v
  }, "")
  out <- c(out, md_row(s, paste(vals, collapse = " | ")))
}

## The gate: each patched build passes every step and agrees with glibc.
gated <- setdiff(rows, c(own, grep("^\\[info\\]", rows, value = TRUE)))
if (gate == "parse") gated <- grep("^as[.]numeric[(]", gated, value = TRUE)
problems <- character()
for (b in grep("-patched$", checked, value = TRUE)) {
  for (s in steps) {
    v <- status[[b]][s]
    if (is.null(v) || is.na(v) || v != "success")
      problems <- c(problems, sprintf("%s: %s is %s", b, s,
                                      if (is.null(v) || is.na(v)) "missing" else v))
  }
  if (!b %in% builds) next # no probes
  for (r in gated) {
    if (!identical(unname(cell(b, r)), unname(cell(ref, r))))
      problems <- c(problems, sprintf("%s: %s is %s, glibc gives %s",
                                      b, r, cell(b, r), cell(ref, r)))
  }
  if (gate == "all" && (is.na(g17_diff[[b]]) || g17_diff[[b]] != 0))
    problems <- c(problems, sprintf("%s: %s %%.17g strings differ from glibc",
                                    b, g17_diff[[b]]))
}
## The new tests must fail unpatched, or they may not test the bug.
for (b in grep("-unpatched$", checked, value = TRUE)) {
  if (isTRUE(status[[b]]["newtest"] == "success"))
    problems <- c(problems, sprintf("%s: the new tests pass unpatched", b))
}
## A check that fails patched but passes unpatched is a regression.
for (a in c("x86_64", "aarch64", "linux")) {
  u <- status[[paste0(a, "-unpatched")]]["check-all"]
  p <- status[[paste0(a, "-patched")]]["check-all"]
  if (isTRUE(u == "success") && !isTRUE(p == "success"))
    problems <- c(problems, sprintf("%s: check-all passes unpatched only", a))
}

out <- c(out, "", "## Verdict", "",
         if (length(problems)) paste("-", problems)
         else "Every patched build passes every step and matches glibc on the gated probes.")
writeLines(out)
if (nzchar(summary_file)) write(out, summary_file, append = TRUE)
if (length(problems)) quit(status = 1)
