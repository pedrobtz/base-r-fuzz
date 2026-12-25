# Replay a harness's corpus, then run it on random 8-byte inputs until the
# first batch with a finding or until the time budget is spent. zufuzz's
# run-once mode only runs inputs it is given, so the inputs are made here.
#
# Usage: Rscript scripts/run_experiment.R [seconds]
library(zufuzz)

budget <- as.numeric(c(commandArgs(trailingOnly = TRUE), 120)[[1L]])
batch_size <- 200L
seed <- 20261225L
harness <- "harnesses/double_roundtrip.R"
corpus <- "corpus/double_roundtrip"
out <- "run-output"
artifacts <- file.path(out, "findings")
dir.create(artifacts, recursive = TRUE, showWarnings = FALSE)

# Bytes in big-endian order, so the hex does not depend on R's formatting.
bits <- function(x) {
  paste0("0x", paste(format(writeBin(x, raw(), endian = "big")), collapse = ""))
}

executions <- 0L
findings <- 0L
first <- NULL
fingerprints <- character()

run_inputs <- function(dir) {
  res <- fuzz_file(harness, corpus = dir, artifact_dir = artifacts, quiet = TRUE)
  ran <- regmatches(res$stdout, regexpr("[0-9]+(?= input\\(s\\))", res$stdout, perl = TRUE))
  if (!identical(res$status, 0L) || !length(ran)) {
    stop("the harness did not run: ", res$stderr)
  }
  executions <<- executions + as.integer(ran)
  findings <<- findings + length(res$findings)
  fingerprints <<- c(fingerprints, vapply(res$findings, function(f) f$fingerprint, ""))
  # Findings come back sorted by hash, so look for the first failing input in
  # the order the inputs ran.
  if (is.null(first) && length(res$findings)) {
    found <- basename(vapply(res$findings, function(f) f$artifact, ""))
    for (path in sort(list.files(dir, full.names = TRUE), method = "radix")) {
      bytes <- readBin(path, "raw", 8L)
      name <- paste0("crash-", digest::digest(bytes, "sha1", serialize = FALSE))
      if (name %in% found) {
        first <<- list(
          x = readBin(bytes, "double", size = 8L, endian = "little"),
          artifact = file.path(artifacts, name),
          message = res$findings[[match(name, found)]]$sidecar$condition$message
        )
        break
      }
    }
  }
}

started <- Sys.time()
elapsed <- function() as.numeric(difftime(Sys.time(), started, units = "secs"))

run_inputs(corpus)
corpus_findings <- findings

set.seed(seed)
batch <- 0L
random_findings <- 0L
while (random_findings == 0L && elapsed() < budget) {
  batch <- batch + 1L
  dir <- file.path(tempdir(), sprintf("batch-%05d", batch))
  dir.create(dir)
  for (i in seq_len(batch_size)) {
    bytes <- as.raw(sample.int(256L, 8L, replace = TRUE) - 1L)
    writeBin(bytes, file.path(dir, sprintf("%05d", i)))
  }
  before <- findings
  run_inputs(dir)
  random_findings <- findings - before
  unlink(dir, recursive = TRUE)
}

replayed <- "-"
first_cells <- c("-", "-", "-", "-")
if (!is.null(first)) {
  replayed <- if (isTRUE(replay(harness, first$artifact)$confirmed)) "yes" else "NO"
  first_cells <- c(
    bits(first$x),
    sprintf("`%s`", sprintf("%.17g", first$x)),
    bits(as.numeric(sprintf("%.17g", first$x))),
    first$message
  )
}

row <- function(...) paste0("| ", paste(c(...), collapse = " | "), " |")
os <- Sys.getenv("MATRIX_OS", unset = Sys.info()[["sysname"]])
summary <- c(
  paste("###", os),
  "",
  sprintf(
    "%s, %s, `sizeof.longdouble` %d, zufuzz %s, seed %d, %.0f s",
    R.version.string, R.version$platform, .Machine$sizeof.longdouble,
    packageVersion("zufuzz"), seed, elapsed()
  ),
  "",
  row("OS", "executions", "findings", "distinct fingerprints", "first failing x", "its `%.17g`", "parsed back", "failed check", "replay confirms"),
  row(rep("---", 9)),
  row(os, executions, findings, length(unique(fingerprints)), first_cells, replayed),
  "",
  sprintf("Corpus findings: %d. The run stops after the first batch of %d with a finding.", corpus_findings, batch_size),
  "",
  "Direct probe of r-bugs#4 (not fuzzing):",
  "",
  row("expression", "result", "correct"),
  row("---", "---", "---"),
  row('`sprintf("%.17g", 0.1)`', sprintf("%.17g", 0.1), "0.10000000000000001"),
  row('`sprintf("%.0f", 2^53-1)`', sprintf("%.0f", 2^53 - 1), "9007199254740991"),
  row('`as.numeric("1.8000000000000003")`', bits(as.numeric("1.8000000000000003")), "0x3ffcccccccccccce"),
  ""
)
writeLines(summary)
writeLines(summary, file.path(out, "summary.md"))
step <- Sys.getenv("GITHUB_STEP_SUMMARY")
if (nzchar(step)) {
  cat(summary, file = step, sep = "\n", append = TRUE)
}
