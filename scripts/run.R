# Run one harness: replay its corpus, then fuzz for the whole budget.
#
# Usage: Rscript scripts/run.R <harness> [seconds] [seed]
#
# - The corpus (corpus/<harness>/) is replayed first. Any finding there
#   whose fingerprint is not known for this platform is a regression.
# - Fuzzing never stops at a finding. Inputs come from the harness's
#   generate(n) in harnesses/<harness>.gen.R, or are random 8-byte strings
#   when it has none. zufuzz's run-once mode only runs the inputs it is
#   given (zufuzz#198), so they are made here, in batches.
# - A fingerprint is one line of a check_failure's message, prefixed with
#   the harness name. zufuzz's own fingerprint leaves the message out, so
#   every check behind one stop() would share it. Any other error is
#   fingerprinted by its class and first line.
# - Findings are grouped by fingerprint and marked known or new against
#   findings/known.tsv for this platform. The table goes to
#   $GITHUB_STEP_SUMMARY and run-output/<harness>/.
# - The exit status is 1 only on a new fingerprint, a corpus regression or
#   a harness that does not run.
# - Stage 9: the corpus and a fixed-seed batch of platform_inputs inputs
#   (from the generator, 500 unless it sets platform_inputs) are run with
#   BRF_PLATFORM_OUT set, so the harness hashes every output
#   (harnesses/lib/platform.R). The seed is PLATFORM_SEED (CI passes the
#   run id, the same in every job of a run), else 9. The hashes, with the
#   fingerprints each input showed, go to run-output/<harness>/platform.tsv.gz
#   and the inputs to platform-inputs.tsv.gz, for scripts/compare.R.
library(zufuzz)

args <- commandArgs(trailingOnly = TRUE)
if (!length(args)) {
  stop("usage: Rscript scripts/run.R <harness> [seconds] [seed]")
}
name <- args[[1L]]
budget <- as.numeric(c(args[-1L], 60)[[1L]])
seed <- as.integer(c(args[-(1:2)], Sys.getenv("FUZZ_SEED", format(Sys.Date(), "%Y%m%d")))[[1L]])
platform_seed <- as.integer(as.numeric(Sys.getenv("PLATFORM_SEED", "9")) %% .Machine$integer.max)

harness <- file.path("harnesses", paste0(name, ".R"))
generator <- file.path("harnesses", paste0(name, ".gen.R"))
corpus <- file.path("corpus", name)
out <- file.path("run-output", name)
keep_per_fingerprint <- 3L
if (!file.exists(harness)) {
  stop("no such harness: ", harness)
}
unlink(out, recursive = TRUE)
dir.create(file.path(out, "findings"), recursive = TRUE, showWarnings = FALSE)

# --- Platform and known fingerprints -----------------------------------

platform_id <- function() {
  os <- switch(Sys.info()[["sysname"]],
    Darwin = "macos",
    Windows = "windows",
    Linux = "linux",
    tolower(Sys.info()[["sysname"]])
  )
  paste(os, R.version$arch, sep = "-")
}
platform <- platform_id()

known <- utils::read.delim("findings/known.tsv",
  colClasses = "character", quote = "", comment.char = "", na.strings = character()
)
stopifnot(identical(names(known), c("fingerprint", "platform", "issue", "note")))
known <- known[known$platform %in% c(platform, "*"), , drop = FALSE]
known <- known[startsWith(known$fingerprint, paste0(name, ": ")), , drop = FALSE]

# --- Inputs -------------------------------------------------------------

gen <- new.env()
if (file.exists(generator)) {
  sys.source(generator, envir = gen)
}
generate <- gen$generate %||% function(n) {
  lapply(seq_len(n), function(i) as.raw(sample.int(256L, 8L, replace = TRUE) - 1L))
}
describe <- gen$describe %||% function(bytes) {
  paste0("0x", paste(format(bytes), collapse = ""))
}

sha1 <- function(bytes) digest::digest(bytes, "sha1", serialize = FALSE)
platform_inputs <- as.integer(gen$platform_inputs %||% 500L)

# --- Findings -----------------------------------------------------------

# One row per fingerprint: how often it was seen, the first input that
# showed it, and up to keep_per_fingerprint artifacts.
seen <- new.env()
# Stage 9: the fingerprints of each hashed input, by its sha1.
input_fps <- new.env()
platform_file <- normalizePath(file.path(out, "platform-raw.tsv"), mustWork = FALSE)
executions <- 0L
failing_inputs <- 0L
order_counter <- 0L

fingerprints_of <- function(finding) {
  cnd <- finding$sidecar$condition
  message <- cnd$message %||% ""
  if ("check_failure" %in% cnd$classes) {
    lines <- strsplit(message, "\n", fixed = TRUE)[[1L]]
  } else {
    first <- strsplit(message, "\n", fixed = TRUE)[[1L]][1L] %||% ""
    lines <- sprintf("%s %s: %s", finding$kind, cnd$classes[[1L]] %||% "", substr(first, 1L, 120L))
  }
  paste0(name, ": ", unique(lines))
}

record <- function(fp, finding, order, origin) {
  row <- seen[[fp]]
  if (is.null(row)) {
    dir <- file.path(out, "findings", substr(sha1(charToRaw(fp)), 1L, 12L))
    dir.create(dir, showWarnings = FALSE)
    writeLines(fp, file.path(dir, "FINGERPRINT"))
    row <- list(
      count = 0L, order = Inf, origin = origin, dir = dir, kept = character(),
      zufuzz = finding$fingerprint
    )
  }
  row$count <- row$count + 1L
  if (length(row$kept) < keep_per_fingerprint) {
    dest <- file.path(row$dir, basename(finding$artifact))
    file.copy(finding$artifact, dest)
    file.copy(paste0(finding$artifact, ".json"), paste0(dest, ".json"))
    row$kept <- c(row$kept, dest)
  }
  if (is.null(row$first) || order < row$order) {
    dest <- file.path(row$dir, basename(finding$artifact))
    if (!dest %in% row$kept) {
      file.copy(finding$artifact, dest)
      file.copy(paste0(finding$artifact, ".json"), paste0(dest, ".json"))
      row$kept <- c(row$kept, dest)
    }
    row$order <- order
    row$origin <- origin
    row$first <- dest
    row$first_bytes <- readBin(finding$artifact, "raw", finding$sidecar$length)
  }
  seen[[fp]] <- row
}

# Runs every file in dir. order_of maps an input's sha1 to its place in
# the order the inputs were made.
run_dir <- function(dir, order_of, origin, hashed = FALSE) {
  artifacts <- tempfile("artifacts-")
  env <- if (hashed) c(BRF_PLATFORM_OUT = platform_file) else character()
  res <- fuzz_file(harness, corpus = dir, engine = "none", artifact_dir = artifacts, quiet = TRUE, env = env)
  # zufuzz#199: the count of executions is only in stdout.
  ran <- regmatches(res$stdout, regexpr("[0-9]+(?= input\\(s\\))", res$stdout, perl = TRUE))
  if (!identical(res$status, 0L) || !length(ran)) {
    message("the harness did not run:\n", res$stdout, "\n", res$stderr)
    quit(status = 1L)
  }
  executions <<- executions + as.integer(ran)
  failing_inputs <<- failing_inputs + length(res$findings)
  for (finding in res$findings) {
    order <- get0(finding$sidecar$sha1, envir = order_of, inherits = FALSE, ifnotfound = Inf)
    fps <- fingerprints_of(finding)
    for (fp in fps) {
      record(fp, finding, order, origin)
    }
    if (hashed) {
      assign(finding$sidecar$sha1, unique(c(get0(finding$sidecar$sha1, input_fps, inherits = FALSE), fps)), envir = input_fps)
    }
  }
  unlink(artifacts, recursive = TRUE)
  invisible(res)
}

started <- Sys.time()
elapsed <- function() as.numeric(difftime(Sys.time(), started, units = "secs"))

# --- Corpus -------------------------------------------------------------

corpus_files <- sort(list.files(corpus, full.names = TRUE), method = "radix")
corpus_order <- new.env()
for (path in corpus_files) {
  order_counter <- order_counter + 1L
  assign(sha1(readBin(path, "raw", file.size(path))), order_counter, envir = corpus_order)
}
platform_bytes <- new.env()
if (length(corpus_files)) {
  run_dir(corpus, corpus_order, "corpus", hashed = TRUE)
  for (path in corpus_files) {
    bytes <- readBin(path, "raw", file.size(path))
    assign(sha1(bytes), bytes, envir = platform_bytes)
  }
}
corpus_fingerprints <- ls(seen)
corpus_executions <- executions

# --- Platform hashes: a fixed-seed batch --------------------------------

set.seed(platform_seed)
dir <- file.path(tempdir(), "platform")
dir.create(dir)
order_of <- new.env()
for (bytes in generate(platform_inputs)) {
  order_counter <- order_counter + 1L
  key <- sha1(bytes)
  if (!exists(key, envir = order_of, inherits = FALSE)) {
    assign(key, order_counter, envir = order_of)
    assign(key, bytes, envir = platform_bytes)
    writeBin(bytes, file.path(dir, key))
  }
}
run_dir(dir, order_of, "fixed", hashed = TRUE)
unlink(dir, recursive = TRUE)
platform_executions <- executions

# --- Fuzzing ------------------------------------------------------------

set.seed(seed)
batch_size <- 500L
batch <- 0L
while (elapsed() < budget) {
  batch <- batch + 1L
  dir <- file.path(tempdir(), sprintf("batch-%05d", batch))
  dir.create(dir)
  order_of <- new.env()
  for (bytes in generate(batch_size)) {
    order_counter <- order_counter + 1L
    key <- sha1(bytes)
    if (!exists(key, envir = order_of, inherits = FALSE)) {
      assign(key, order_counter, envir = order_of)
      writeBin(bytes, file.path(dir, key))
    }
  }
  t0 <- elapsed()
  run_dir(dir, order_of, "fuzz")
  unlink(dir, recursive = TRUE)
  # Aim for batches of about 15 s, never past the budget by much.
  per_input <- max(elapsed() - t0, 0.1) / batch_size
  remaining <- budget - elapsed()
  batch_size <- as.integer(max(100, min(20000, 15 / per_input, remaining / per_input)))
}

# --- Classification -----------------------------------------------------

fps <- ls(seen)
rows <- lapply(fps, function(fp) seen[[fp]])
names(rows) <- fps
is_known <- fps %in% known$fingerprint
issue_of <- known$issue[match(fps, known$fingerprint)]
in_corpus <- fps %in% corpus_fingerprints
new_fps <- fps[!is_known]
regressions <- fps[in_corpus & !is_known]

# Replay the first input of each fingerprint: zufuzz must reproduce it and
# the message must still carry the fingerprint's line.
replayed <- vapply(fps, function(fp) {
  row <- seen[[fp]]
  r <- tryCatch(replay(harness, row$first), error = function(e) NULL)
  line <- sub(paste0("^", name, ": "), "", fp)
  ok <- !is.null(r) && isTRUE(r$confirmed) &&
    line %in% strsplit(r$condition$message %||% "", "\n", fixed = TRUE)[[1L]]
  if (ok) "yes" else "NO"
}, "")

# --- Platform hashes ----------------------------------------------------

platform_rows <- if (file.exists(platform_file) && file.size(platform_file) > 0) {
  utils::read.delim(platform_file,
    header = FALSE, colClasses = "character", quote = "", comment.char = "",
    na.strings = character(),
    col.names = c("input", "output", "hash", "hash_na", "reference", "check", "documented", "class", "shown")
  )
} else {
  NULL
}
unlink(platform_file)
if (!is.null(platform_rows)) {
  status_of <- function(fp) {
    i <- match(fp, known$fingerprint)
    if (is.na(i)) paste(fp, "[new]") else paste0(fp, " [known ", known$issue[[i]], "]")
  }
  platform_rows <- cbind(
    harness = name, platform = platform,
    r = paste(R.version$major, R.version$minor, R.version$`svn rev`, sep = "."),
    platform_rows
  )
  con <- gzfile(file.path(out, "platform.tsv.gz"), "w")
  utils::write.table(platform_rows, con, sep = "\t", quote = FALSE, row.names = FALSE)
  close(con)
  # One line per input: its sha1, how the summary shows it, its bytes in
  # hex, and the fingerprints it showed here, with their status.
  keys <- unique(platform_rows$input)
  con <- gzfile(file.path(out, "platform-inputs.tsv.gz"), "w")
  writeLines(vapply(keys, function(key) {
    bytes <- get0(key, platform_bytes, inherits = FALSE)
    if (is.null(bytes)) bytes <- raw()
    fps <- get0(key, input_fps, inherits = FALSE)
    paste(key, gsub("[\t\n\r]", " ", describe(bytes)), paste(format(bytes), collapse = ""),
      if (is.null(fps)) "" else paste(vapply(fps, status_of, ""), collapse = " ;; "),
      sep = "\t"
    )
  }, ""), con)
  close(con)
}

# --- Summary ------------------------------------------------------------

cell <- function(x) gsub("|", "\\|", x, fixed = TRUE)
row_md <- function(...) paste0("| ", paste(cell(c(...)), collapse = " | "), " |")
ord <- order(is_known, -vapply(rows, `[[`, 0L, "count"))
table_lines <- if (length(fps)) {
  c(
    row_md("fingerprint", "count", "first input", "from", "replays", "status"),
    row_md(rep("---", 6)),
    vapply(ord, function(i) {
      row <- rows[[i]]
      status <- if (is_known[[i]]) paste("known", issue_of[[i]]) else "**NEW**"
      row_md(
        paste0("`", fps[[i]], "`"), row$count, paste0("`", describe(row$first_bytes), "`"),
        row$origin, replayed[[i]], status
      )
    }, "")
  )
} else {
  "No findings."
}
unseen <- setdiff(known$fingerprint, fps)
verdict <- if (length(new_fps) || length(regressions)) "FAIL" else "pass"
summary <- c(
  sprintf("### %s on %s: %s", name, platform, verdict),
  "",
  sprintf(
    "%s, %s, `sizeof.longdouble` %d, zufuzz %s, seed %d, %.0f s, %d executions (%d from the corpus, %d from the platform batch of seed %d), %d failing inputs, %d hashed outputs.",
    R.version.string, R.version$platform, .Machine$sizeof.longdouble,
    packageVersion("zufuzz"), seed, elapsed(), executions, corpus_executions,
    platform_executions - corpus_executions, platform_seed, failing_inputs,
    if (is.null(platform_rows)) 0L else nrow(platform_rows)
  ),
  "",
  table_lines,
  "",
  if (length(regressions)) {
    c(sprintf("Corpus regressions: %s.", paste0("`", regressions, "`", collapse = ", ")), "")
  },
  if (length(unseen)) {
    c(
      sprintf(
        "Known for %s but not seen in this run (fixed, or just not hit): %s.",
        platform, paste0("`", unseen, "`", collapse = ", ")
      ),
      ""
    )
  }
)
writeLines(summary)
writeLines(summary, file.path(out, "summary.md"))
step <- Sys.getenv("GITHUB_STEP_SUMMARY")
if (nzchar(step)) {
  cat(summary, file = step, sep = "\n", append = TRUE)
}

if (length(fps)) {
  tsv <- data.frame(
    fingerprint = fps,
    platform = platform,
    r_version = R.version.string,
    count = vapply(rows, `[[`, 0L, "count"),
    first_input = vapply(rows, function(r) describe(r$first_bytes), ""),
    first_artifact = vapply(rows, function(r) basename(r$first), ""),
    from = vapply(rows, `[[`, "", "origin"),
    replays = replayed,
    status = ifelse(is_known, "known", "new"),
    issue = ifelse(is_known, issue_of, ""),
    zufuzz_fingerprint = vapply(rows, `[[`, "", "zufuzz")
  )
  utils::write.table(tsv, file.path(out, "fingerprints.tsv"),
    sep = "\t", quote = FALSE, row.names = FALSE
  )
}

if (verdict == "FAIL") {
  quit(status = 1L)
}
