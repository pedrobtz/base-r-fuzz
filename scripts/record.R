# Keep what a run found after its artifacts expire.
#
# Usage: Rscript scripts/record.R <artifacts> <log>
#
# <artifacts> holds a run's artifacts, one directory each:
# findings-<os>-r-<release|devel> and compare-platforms from fuzz.yml,
# findings-sanitised-<harness> from sanitised.yml. <log> is a checkout of
# the findings-log branch, which this updates:
#   - findings.tsv: one row per fingerprint and platform that was new when
#     a run saw it, with when it was first and last seen, in how many
#     runs, and its first input. `issue` is filled in once the fingerprint
#     has a row in findings/known.tsv; until then it is to be triaged.
#   - inputs/<harness>-<sha1>: those inputs, ready to copy to
#     corpus/<harness>/, and <name>.log, the sanitizer's report if any.
#   - runs.tsv: one row per run, job and harness. A harness that left no
#     summary (it did not run, or its job was cancelled) is "no result".
#   - README.md: the findings to triage, one row per input, and the runs.
#
# RUN_ID, RUN_DATE (YYYY-MM-DD) and WORKFLOW name the run; they default to
# the current one. A run that is already in runs.tsv is not added again:
# the issues and README.md are only brought up to date.

args <- commandArgs(trailingOnly = TRUE)
if (length(args) != 2L) {
  stop("usage: Rscript scripts/record.R <artifacts> <log>")
}
artifacts <- args[[1L]]
log_dir <- args[[2L]]
env <- function(name, default) {
  value <- Sys.getenv(name)
  if (nzchar(value)) value else default
}
run <- env("RUN_ID", Sys.getenv("GITHUB_RUN_ID"))
date <- env("RUN_DATE", format(Sys.time(), "%Y-%m-%d", tz = "UTC"))
workflow <- env("WORKFLOW", Sys.getenv("GITHUB_WORKFLOW"))
run_url <- "https://github.com/pedrobtz/base-r-fuzz/actions/runs/"
stopifnot(nzchar(run), nzchar(workflow))

finding_cols <- c(
  "fingerprint", "platform", "issue", "first_seen", "first_run", "last_seen",
  "last_run", "runs", "r_version", "replays", "input", "input_file"
)
run_cols <- c(
  "date", "run", "workflow", "job", "harness", "verdict", "new", "r_version",
  "seconds", "executions"
)

read_tsv <- function(path, cols = NULL) {
  if (!file.exists(path)) {
    return(as.data.frame(sapply(cols, function(x) character(), simplify = FALSE)))
  }
  utils::read.delim(path, colClasses = "character", quote = "", comment.char = "", na.strings = character())
}
write_tsv <- function(x, path) {
  utils::write.table(x, path, sep = "\t", quote = FALSE, row.names = FALSE, eol = "\n")
}
rbind_rows <- function(rows) do.call(rbind, rows)

dir.create(file.path(log_dir, "inputs"), recursive = TRUE, showWarnings = FALSE)
findings <- read_tsv(file.path(log_dir, "findings.tsv"), finding_cols)
runs <- read_tsv(file.path(log_dir, "runs.tsv"), run_cols)
recorded <- run %in% runs$run

# --- What this run found ------------------------------------------------

# Copies an input into inputs/ under its SHA-1, with a sanitizer's report.
keep_input <- function(harness, sha1, bytes, report = character()) {
  name <- paste0(harness, "-", sha1)
  writeBin(bytes, file.path(log_dir, "inputs", name))
  if (length(report)) {
    writeLines(utils::head(report, 200L), file.path(log_dir, "inputs", paste0(name, ".log")), useBytes = TRUE)
  }
  file.path("inputs", name)
}

read_harness <- function(dir) {
  harness <- basename(dir)
  path <- file.path(dir, "fingerprints.tsv")
  if (!file.exists(path)) {
    return(NULL)
  }
  fps <- read_tsv(path)
  fps <- fps[fps$status == "new", , drop = FALSE]
  if (!nrow(fps)) {
    return(NULL)
  }
  files <- list.files(file.path(dir, "findings"), recursive = TRUE, full.names = TRUE)
  fps$input_file <- vapply(fps$first_artifact, function(artifact) {
    file <- files[basename(files) == artifact]
    if (!length(file)) {
      return("")
    }
    report <- paste0(file[[1L]], ".log")
    keep_input(
      harness, sub("^.*-", "", artifact), readBin(file[[1L]], "raw", file.size(file[[1L]])),
      if (file.exists(report)) readLines(report, warn = FALSE) else character()
    )
  }, "")
  data.frame(
    fingerprint = fps$fingerprint, platform = fps$platform, r_version = fps$r_version,
    replays = fps$replays, input = fps$first_input, input_file = fps$input_file
  )
}

# The compare job's: "platforms: ..." fingerprints, whose platform in
# known.tsv is "*" or the R version's group.
read_compare <- function(path) {
  diffs <- read_tsv(path)
  diffs <- diffs[diffs$kind == "unexplained", , drop = FALSE]
  diffs <- diffs[!duplicated(diffs[c("why", "group")]) & !is_known(diffs$why, diffs$group), , drop = FALSE]
  if (!nrow(diffs)) {
    return(NULL)
  }
  files <- vapply(seq_len(nrow(diffs)), function(i) {
    hex <- diffs$hex[[i]]
    at <- seq_len(nchar(hex) %/% 2L) * 2L
    keep_input(diffs$harness[[i]], diffs$input[[i]], as.raw(strtoi(substring(hex, at - 1L, at), 16L)))
  }, "")
  data.frame(
    fingerprint = diffs$why, platform = diffs$group, r_version = diffs$group,
    replays = "", input = diffs$describe, input_file = files
  )
}

known <- read_tsv(file.path("findings", "known.tsv"))
known_issue <- function(fingerprint, platform) {
  vapply(seq_along(fingerprint), function(i) {
    issue <- known$issue[known$fingerprint == fingerprint[[i]] & known$platform %in% c("*", platform[[i]])]
    if (length(issue)) issue[[1L]] else ""
  }, "")
}
is_known <- function(fingerprint, platform) nzchar(known_issue(fingerprint, platform))

read_run <- function(job, harness, dir) {
  row <- as.data.frame(as.list(stats::setNames(rep("", length(run_cols)), run_cols)))
  row[c("date", "run", "workflow", "job", "harness", "verdict")] <-
    list(date, run, workflow, job, harness, "no result")
  path <- file.path(dir, "summary.md")
  if (file.exists(path)) {
    text <- readLines(path, warn = FALSE, encoding = "UTF-8")
    pick <- function(pattern) {
      hit <- regmatches(text, regexec(pattern, text))
      hit <- hit[lengths(hit) == 2L]
      if (length(hit)) hit[[1L]][[2L]] else ""
    }
    row$verdict <- pick("^### .* on .*: (\\S+)$")
    row$r_version <- pick("^(R [^,]*),")
    row$seconds <- pick(", ([0-9]+) s, [0-9]+ executions")
    row$executions <- pick(", ([0-9]+) executions")
    fps <- file.path(dir, "fingerprints.tsv")
    row$new <- as.character(if (file.exists(fps)) sum(read_tsv(fps)$status == "new") else 0L)
  }
  row
}

all_harnesses <- sub("\\.R$", "", basename(Sys.glob("harnesses/*.R")))
all_harnesses <- all_harnesses[!endsWith(all_harnesses, ".gen")]
jobs <- if (recorded) character() else basename(list.dirs(artifacts, recursive = FALSE))
found <- list()
ran <- list()
sanitised <- startsWith(jobs, "findings-sanitised-")
if (!recorded && (any(sanitised) || workflow == "sanitised")) {
  for (harness in all_harnesses) {
    dir <- file.path(artifacts, paste0("findings-sanitised-", harness), harness)
    found <- c(found, list(read_harness(dir)))
    ran <- c(ran, list(read_run("sanitised", harness, dir)))
  }
}
for (job in grep("^findings-.*-r-(release|devel)$", jobs, value = TRUE)) {
  for (harness in all_harnesses) {
    dir <- file.path(artifacts, job, harness)
    found <- c(found, list(read_harness(dir)))
    ran <- c(ran, list(read_run(sub("^findings-", "", job), harness, dir)))
  }
}
differences <- file.path(artifacts, "compare-platforms", "differences.tsv")
if (!recorded && file.exists(differences)) {
  found <- c(found, list(read_compare(differences)))
}
if (!recorded && !length(ran)) {
  stop("no findings-* artifacts in ", artifacts)
}
if (!recorded) runs <- rbind(runs, rbind_rows(ran))

# --- Merge --------------------------------------------------------------

found <- rbind_rows(found)
if (!is.null(found)) {
  # release and devel jobs share a platform: one row for both
  found <- found[!duplicated(found[c("fingerprint", "platform")]), , drop = FALSE]
  at <- match(paste(found$fingerprint, found$platform), paste(findings$fingerprint, findings$platform))
  again <- at[!is.na(at)]
  findings$last_seen[again] <- date
  findings$last_run[again] <- run
  findings$runs[again] <- as.character(as.integer(findings$runs[again]) + 1L)
  first <- found[is.na(at), , drop = FALSE]
  if (nrow(first)) {
    first[c("issue", "first_seen", "first_run", "last_seen", "last_run", "runs")] <-
      list("", date, run, date, run, "1")
    findings <- rbind(findings, first[finding_cols])
  }
}
findings$issue <- known_issue(findings$fingerprint, findings$platform)
findings <- findings[order(findings$fingerprint, findings$platform, method = "radix"), , drop = FALSE]

# Inputs that no row points to any more.
kept <- list.files(file.path(log_dir, "inputs"))
unlink(file.path(log_dir, "inputs", kept[!sub("\\.log$", "", kept) %in% basename(findings$input_file)]))

# --- README -------------------------------------------------------------

cell <- function(x) gsub("|", "\\|", gsub("`", "'", x, fixed = TRUE), fixed = TRUE)
row_md <- function(...) paste("|", paste(..., sep = " | "), "|")
link <- function(run) sprintf("[%s](%s%s)", run, run_url, run)

open <- findings[!nzchar(findings$issue), , drop = FALSE]
groups <- split(open, factor(open$input_file, unique(open$input_file)))
triage <- vapply(groups, function(g) {
  row_md(
    paste0("`", cell(g$fingerprint[[1L]]), "`", if (length(unique(g$fingerprint)) > 1L) sprintf(" and %d more", length(unique(g$fingerprint)) - 1L)),
    paste(sort(unique(g$platform)), collapse = ", "),
    paste0("`", cell(substr(g$input[[1L]], 1L, 120L)), "`"),
    sprintf("[input](%s)%s", g$input_file[[1L]], if (file.exists(file.path(log_dir, paste0(g$input_file[[1L]], ".log")))) sprintf(", [report](%s.log)", g$input_file[[1L]]) else ""),
    min(g$first_seen), link(g$last_run[[which.max(as.Date(g$last_seen))]]), max(as.integer(g$runs))
  )
}, "")

by_run <- split(runs, factor(runs$run, rev(unique(runs$run))))
history <- vapply(by_run, function(r) {
  count <- function(verdict) sum(r$verdict == verdict)
  row_md(
    r$date[[1L]], r$workflow[[1L]], link(r$run[[1L]]), length(unique(r$job)),
    count("pass"), count("FAIL"), count("no result")
  )
}, "")

writeLines(c(
  "# Findings log", "",
  "Written by `scripts/record.R` after every scheduled and manual run.",
  "`findings.tsv` has every fingerprint, `runs.tsv` every harness run.", "",
  "To triage a finding, follow `findings/README.md` on `main`: copy its input to",
  "`corpus/<harness>/` and add its row to `findings/known.tsv`. The next run then",
  "moves it off this list. If the harness was wrong, fix it and delete the",
  "finding's rows from `findings.tsv`.", "",
  sprintf("## To triage: %d fingerprints from %d inputs", length(unique(open$fingerprint)), length(groups)), "",
  row_md("fingerprint", "platforms", "first input", "files", "first seen", "last run", "runs"),
  row_md("---", "---", "---", "---", "---", "---", "---"),
  triage, "",
  "## Runs", "",
  "Counts of harness runs, over all of the run's jobs.", "",
  row_md("date", "workflow", "run", "jobs", "pass", "FAIL", "no result"),
  row_md("---", "---", "---", "---", "---", "---", "---"),
  history
), file.path(log_dir, "README.md"), useBytes = TRUE)

write_tsv(findings, file.path(log_dir, "findings.tsv"))
write_tsv(runs, file.path(log_dir, "runs.tsv"))
message(sprintf("run %s: %d harness runs, %d fingerprints to triage in all", run, sum(runs$run == run), length(unique(open$fingerprint))))
