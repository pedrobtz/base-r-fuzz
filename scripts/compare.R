# Stage 9: compare the platforms of one CI run.
#
# Usage: Rscript scripts/compare.R <artifacts>
#
# <artifacts> holds one directory per job, findings-<os>-r-<release|devel>,
# each with run-output/<harness>/platform.tsv.gz and
# platform-inputs.tsv.gz from scripts/run.R. The jobs of one R version
# (release or devel) are compared with each other, input by input and
# output by output, by the hashes of the outputs
# (harnesses/lib/platform.R).
#
# An output that differs between platforms is explained when, leaving
# out each platform where
#   - a check judged it and failed: the input has a fingerprint line
#     "<harness>: <check>: ..." there, known or new (a new one already
#     fails that job);
#   - or the harness accepted it as a documented platform difference;
# the remaining platforms all agree, or differ exactly as the oracle's
# reference differs (R follows its oracle, as the C runtime differs).
# A difference in NA against NaN only is left out: ?NA leaves which one
# comes out to the platform.
#
# Every other difference is unexplained. Its fingerprint is
#   platforms: <harness>: <output>: <class>: differs on <platforms>
# where the platforms are those, among the ones left in, whose value is
# not the reference group's: the group of Linux x86_64, else of macOS
# arm64, else of Windows x86_64 (the first one left in). When the
# oracle's reference is one value on all of them and some platforms
# give it, the tail is instead
#   not the oracle's value on <the platforms that do not>.
# differences.tsv has the full partition and the values.
# A fingerprint in findings/known.tsv (platform "*", "r-release" or
# "r-devel") is counted; only a new one fails this job.
#
# The tables go to $GITHUB_STEP_SUMMARY and compare-output/summary.md,
# every difference to compare-output/differences.tsv.

args <- commandArgs(trailingOnly = TRUE)
root <- if (length(args)) args[[1L]] else "artifacts"
out <- "compare-output"
dir.create(out, showWarnings = FALSE)

`%||%` <- function(a, b) if (is.null(a)) b else a

known <- utils::read.delim("findings/known.tsv",
  colClasses = "character", quote = "", comment.char = "", na.strings = character()
)
known <- known[startsWith(known$fingerprint, "platforms: "), , drop = FALSE]

read_tsv <- function(path, header = TRUE, col.names = NULL) {
  args <- list(path,
    header = header, colClasses = "character", quote = "", comment.char = "",
    na.strings = character(), sep = "\t"
  )
  if (!is.null(col.names)) args$col.names <- col.names
  do.call(utils::read.delim, args)
}

jobs <- list.dirs(root, recursive = FALSE)
jobs <- jobs[grepl("^findings-.*-r-(release|devel)$", basename(jobs))]
if (!length(jobs)) {
  stop("no findings-<os>-r-<version> artifacts in ", root)
}

rows <- list()
inputs <- list()
for (job in jobs) {
  group <- sub("^findings-.*-r-", "r-", basename(job))
  for (path in list.files(job, "^platform\\.tsv\\.gz$", recursive = TRUE, full.names = TRUE)) {
    r <- read_tsv(path)
    if (!nrow(r)) next
    r$group <- group
    rows[[length(rows) + 1L]] <- r
    ip <- file.path(dirname(path), "platform-inputs.tsv.gz")
    if (file.exists(ip)) {
      i <- read_tsv(ip, header = FALSE, col.names = c("input", "describe", "hex", "fingerprints"))
      i$harness <- r$harness[[1L]]
      i$platform <- r$platform[[1L]]
      i$group <- group
      inputs[[length(inputs) + 1L]] <- i
    }
  }
}
rows <- do.call(rbind, rows)
inputs <- do.call(rbind, inputs)
fps_of <- new.env()
for (k in seq_len(nrow(inputs))) {
  assign(paste(inputs$group[[k]], inputs$platform[[k]], inputs$harness[[k]], inputs$input[[k]]),
    if (nzchar(inputs$fingerprints[[k]])) strsplit(inputs$fingerprints[[k]], " ;; ", fixed = TRUE)[[1L]] else character(),
    envir = fps_of
  )
}
describe_of <- new.env()
for (k in seq_len(nrow(inputs))) {
  key <- paste(inputs$harness[[k]], inputs$input[[k]])
  if (!exists(key, envir = describe_of, inherits = FALSE)) {
    assign(key, c(inputs$describe[[k]], inputs$hex[[k]]), envir = describe_of)
  }
}

# The fingerprint lines of one input on one platform that a check owns.
flagging <- function(group, platform, harness, input, check) {
  fps <- get0(paste(group, platform, harness, input), envir = fps_of, inherits = FALSE) %||% character()
  if (!length(fps) || !nzchar(check)) {
    return(character())
  }
  lines <- sub(paste0("^", harness, ": "), "", fps)
  prefixes <- paste0(strsplit(check, "|", fixed = TRUE)[[1L]], ": ")
  fps[vapply(lines, function(l) any(startsWith(l, prefixes)), NA)]
}

partition <- function(platform, hash) {
  groups <- vapply(split(platform, hash), function(p) paste(sort(p), collapse = " "), "")
  paste(sort(groups), collapse = " | ")
}

# The platforms outside the reference group: the group of the first of
# reference_platforms present (glibc's and macOS's C libraries format and
# parse correctly), else the largest group. The full partition is in
# differences.tsv; the fingerprint names only these, so that one bug
# keeps one fingerprint whichever other platforms a check flagged.
reference_platforms <- c("linux-x86_64", "macos-aarch64", "windows-x86_64", "windows-aarch64")
differs_on <- function(platform, hash) {
  first <- reference_platforms[reference_platforms %in% platform][[1L]]
  sort(platform[hash != hash[platform == first][[1L]]])
}

# The same groups with the value each shows (platform_show()).
values_of <- function(platform, hash, shown, n = 160L) {
  if (is.null(shown)) {
    return("")
  }
  groups <- split(seq_along(platform), hash)
  text <- vapply(groups, function(i) {
    v <- shown[i[[1L]]]
    paste0(paste(sort(platform[i]), collapse = " "), ": ", if (nchar(v) > n) paste0(substr(v, 1L, n), "...") else v)
  }, "")
  paste(sort(text), collapse = " | ")
}

# --- Compare ------------------------------------------------------------

rows <- rows[!duplicated(paste(rows$group, rows$platform, rows$harness, rows$input, rows$output, sep = "\r")), , drop = FALSE]
key <- paste(rows$group, rows$harness, rows$input, rows$output, sep = "\r")
n_platforms <- table(key)
n_hashes <- table(key[!duplicated(paste(key, rows$hash, sep = "\r"))])
gh <- unique(rows[c("group", "harness")])
first_of_key <- !duplicated(key)
stats <- list()
bump <- function(group, harness, what, by = 1L) {
  k <- paste(group, harness, what, sep = "\r")
  stats[[k]] <<- (stats[[k]] %||% 0L) + by
}
multi <- names(n_platforms)[n_platforms >= 2L]
for (k in seq_len(nrow(gh))) {
  sel <- first_of_key & rows$group == gh$group[[k]] & rows$harness == gh$harness[[k]]
  keys <- key[sel]
  bump(gh$group[[k]], gh$harness[[k]], "compared", sum(keys %in% multi))
  bump(gh$group[[k]], gh$harness[[k]], "on one platform", sum(!keys %in% multi))
}
differing <- names(n_hashes)[n_hashes >= 2L]
by_key <- split(which(key %in% differing), key[key %in% differing])
results <- vector("list", length(by_key))
n <- 0L
for (idx in by_key) {
  r <- rows[idx, , drop = FALSE]
  group <- r$group[[1L]]
  harness <- r$harness[[1L]]
  bump(group, harness, "differ")
  if (length(unique(r$hash_na)) == 1L) {
    kind <- "excluded"
    why <- "NA against NaN only (?NA)"
  } else {
    flags <- lapply(seq_len(nrow(r)), function(k) {
      flagging(group, r$platform[[k]], harness, r$input[[k]], r$check[[k]])
    })
    flagged <- lengths(flags) > 0L
    documented <- nzchar(r$documented) & !flagged
    clean <- !flagged & !documented
    agree <- length(unique(r$hash[clean])) <= 1L
    follows <- !agree && all(nzchar(r$reference[clean])) && {
      pairs <- unique(paste(r$hash[clean], r$reference[clean]))
      length(pairs) == length(unique(r$hash[clean])) && length(pairs) == length(unique(r$reference[clean]))
    }
    reasons <- c(
      if (any(flagged)) {
        f <- unique(unlist(flags))
        paste0("finding on ", paste(sort(r$platform[flagged]), collapse = " "), ": ",
          paste(unique(sub("^.*\\[(known [^]]*|new)\\]$", "\\1", f)), collapse = ", "))
      },
      if (any(documented)) {
        paste0("documented on ", paste(sort(r$platform[documented]), collapse = " "), ": ",
          paste(unique(r$documented[documented]), collapse = "; "))
      },
      if (follows) "the oracle's reference differs the same way"
    )
    if (agree || follows) {
      kind <- "explained"
      why <- paste(reasons, collapse = "; ")
    } else {
      kind <- "unexplained"
      first <- which(clean)[order(r$platform[clean])][[1L]]
      # Where the oracle gives one value on every platform, it says which
      # platforms are wrong; otherwise the partition is all there is.
      ref <- unique(r$reference[clean])
      wrong <- sort(r$platform[clean & r$hash != r$reference])
      tail <- if (length(ref) == 1L && nzchar(ref) && length(wrong) < sum(clean)) {
        paste("not the oracle's value on", paste(wrong, collapse = " "))
      } else {
        paste("differs on", paste(differs_on(r$platform[clean], r$hash[clean]), collapse = " "))
      }
      why <- paste0(
        "platforms: ", harness, ": ", r$output[[1L]], ": ",
        if (nzchar(r$class[[first]])) paste0(r$class[[first]], ": "),
        tail
      )
    }
  }
  bump(group, harness, kind)
  n <- n + 1L
  d <- get0(paste(harness, r$input[[1L]]), envir = describe_of, inherits = FALSE) %||% c("", "")
  results[[n]] <- data.frame(
    group = group, harness = harness, output = r$output[[1L]], input = r$input[[1L]],
    kind = kind, why = why, partition = partition(r$platform, r$hash),
    values = values_of(r$platform, r$hash, r$shown),
    describe = d[[1L]], hex = d[[2L]]
  )
}
diffs <- if (n) do.call(rbind, results[seq_len(n)]) else NULL

# --- Report -------------------------------------------------------------

cell <- function(x) gsub("|", "\\|", x, fixed = TRUE)
row_md <- function(...) paste0("| ", paste(cell(c(...)), collapse = " | "), " |")
short <- function(x, n = 80L) ifelse(nchar(x) > n, paste0(substr(x, 1L, n), "..."), x)
stat <- function(group, harness, what) stats[[paste(group, harness, what, sep = "\r")]] %||% 0L

new_fps <- character()
summary <- c("## Platforms agree", "")
for (group in sort(unique(rows$group))) {
  g <- rows[rows$group == group, , drop = FALSE]
  platforms <- sort(unique(g$platform))
  summary <- c(summary,
    sprintf("### R %s: %s", sub("^r-", "", group), paste(platforms, collapse = ", ")), "",
    row_md("harness", "inputs", "outputs compared", "differ", "NA/NaN only", "explained", "unexplained", "on one platform"),
    row_md(rep("---", 8))
  )
  for (harness in sort(unique(g$harness))) {
    summary <- c(summary, row_md(
      harness, length(unique(g$input[g$harness == harness])),
      stat(group, harness, "compared"), stat(group, harness, "differ"), stat(group, harness, "excluded"),
      stat(group, harness, "explained"), stat(group, harness, "unexplained"), stat(group, harness, "on one platform")
    ))
  }
  summary <- c(summary, "")
  d <- if (is.null(diffs)) NULL else diffs[diffs$group == group, , drop = FALSE]
  un <- if (is.null(d)) NULL else d[d$kind == "unexplained", , drop = FALSE]
  if (!is.null(un) && nrow(un)) {
    counts <- table(un$why)
    ord <- order(-as.integer(counts))
    fps <- names(counts)[ord]
    status <- vapply(fps, function(fp) {
      i <- match(fp, known$fingerprint[known$platform %in% c("*", group)])
      if (is.na(i)) "**NEW**" else paste("known", known$issue[known$platform %in% c("*", group)][[i]])
    }, "")
    new_fps <- c(new_fps, fps[status == "**NEW**"])
    summary <- c(summary, "Unexplained differences:", "",
      row_md("fingerprint", "count", "first input", "values", "status"),
      row_md(rep("---", 5)),
      vapply(seq_along(fps), function(k) {
        first <- un[un$why == fps[[k]], , drop = FALSE][1L, ]
        row_md(paste0("`", fps[[k]], "`"), counts[[fps[[k]]]], paste0("`", short(first$describe), "`"), paste0("`", short(first$values, 200L), "`"), status[[k]])
      }, ""), ""
    )
  }
  ex <- if (is.null(d)) NULL else d[d$kind != "unexplained", , drop = FALSE]
  if (!is.null(ex) && nrow(ex)) {
    k <- paste(ex$harness, ex$output, ex$why, sep = "\r")
    counts <- table(k)
    ord <- order(-as.integer(counts))
    summary <- c(summary, "Explained or left out:", "",
      row_md("harness", "output", "count", "why", "first input"),
      row_md(rep("---", 5)),
      vapply(names(counts)[ord], function(key) {
        first <- ex[k == key, , drop = FALSE][1L, ]
        row_md(first$harness, first$output, counts[[key]], short(first$why, 160L), paste0("`", short(first$describe, 60L), "`"))
      }, ""), ""
    )
  }
}
unseen <- setdiff(known$fingerprint, if (is.null(diffs)) character() else diffs$why[diffs$kind == "unexplained"])
if (length(unseen)) {
  summary <- c(summary, sprintf("Known but not seen in this run: %s.", paste0("`", unseen, "`", collapse = ", ")), "")
}
verdict <- if (length(new_fps)) "FAIL" else "pass"
summary <- c(summary, sprintf("Verdict: %s (%d new unexplained fingerprints).", verdict, length(unique(new_fps))))

writeLines(summary)
writeLines(summary, file.path(out, "summary.md"))
if (!is.null(diffs)) {
  utils::write.table(diffs, file.path(out, "differences.tsv"), sep = "\t", quote = FALSE, row.names = FALSE)
}
step <- Sys.getenv("GITHUB_STEP_SUMMARY")
if (nzchar(step)) {
  cat(summary, file = step, sep = "\n", append = TRUE)
}
if (verdict == "FAIL") {
  quit(status = 1L)
}
