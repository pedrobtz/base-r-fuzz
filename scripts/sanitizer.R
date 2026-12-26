# Stage 10: reading sanitizer reports out of a harness's stderr, input by
# input. Sourced by scripts/run.R when BRF_SANITIZER is set.
#
# R is built with ASan and UBSan, both recoverable (-fsanitize-recover=
# address, and UBSan recovers by default), and run with halt_on_error=0,
# so most reports leave the process running and the batch goes on. Some
# ASan reports end it anyway (a SEGV, a double free, a stack overflow).
#
# zufuzz's run-once mode does not look at a child's stderr unless the
# child dies, and then it has no artifact to give the report to (zufuzz
# #208), so the runner attributes reports itself. Each harness frames
# every input on stderr (harnesses/lib/platform.R, BRF_SANITIZER_MARKS):
#
#   @@brf-input <sha1> start@@
#   ... anything the input made a sanitizer write ...
#   @@brf-input <sha1> end@@
#
# A report inside a frame belongs to that input. A frame that opens and
# never closes is the input that ended the process; inputs that never
# opened a frame are run again in a fresh process. Reports outside every
# frame come from starting R, loading packages or exiting.
#
# UBSan reports each source location once per process, so a report's count
# is the number of inputs that showed it first in their batch, not every
# input that reached it.
#
# A fingerprint is
#
#   <harness>: sanitizer: <ASan|UBSan>: <kind>: <file>:<function>
#
# where <kind> is ASan's bug type (heap-buffer-overflow, SEGV, ...) or
# UBSan's check (signed-integer-overflow, float-cast-overflow, ...), and
# <file>:<function> is the top frame in R's sources, the file relative to
# the source tree (src/main/arithmetic.c). Never an address, a line, a
# column or a value: those change with every build or input. Frames of
# the sanitizer runtime and the C library are skipped. A report whose top
# remaining frame is in a package (the oracle, zufuzz) names it as
# `package <pkg>: <file>:<function>`: that is not R's code.

sanitizer_mark_pattern <- "^@@brf-input ([0-9a-f]{40}) (start|end)@@$"

# Splits a child's stderr into the lines of each input's frame, the lines
# outside every frame, and which inputs started and ended.
split_marked_log <- function(text) {
  lines <- unlist(strsplit(paste(text, collapse = "\n"), "\n", fixed = TRUE))
  m <- regmatches(lines, regexec(sanitizer_mark_pattern, lines))
  is_mark <- lengths(m) == 3L
  segments <- list()
  outside <- character()
  started <- character()
  ended <- character()
  current <- NULL
  for (i in seq_along(lines)) {
    if (is_mark[[i]]) {
      key <- m[[i]][[2L]]
      if (m[[i]][[3L]] == "start") {
        started <- c(started, key)
        current <- key
        if (is.null(segments[[key]])) segments[[key]] <- character()
      } else {
        ended <- c(ended, key)
        current <- NULL
      }
    } else if (is.null(current)) {
      outside <- c(outside, lines[[i]])
    } else {
      segments[[current]] <- c(segments[[current]], lines[[i]])
    }
  }
  list(segments = segments, outside = outside, started = unique(started), ended = unique(ended))
}

frame_pattern <- "^\\s*#[0-9]+\\s+0x[0-9a-fA-F]+\\s+(in\\s+)?(.*)$"
ubsan_pattern <- "^(\\S+):[0-9]+(:[0-9]+)?: runtime error: (.*)$"
asan_pattern <- "^==[0-9]+==\\s*ERROR: AddressSanitizer: (.*)$"

# UBSan's check, from the text of its message (gcc's libubsan and clang's
# compiler-rt write the same messages). The SUMMARY line, when the runtime
# writes one with report_error_type=1, wins.
ubsan_kind <- function(message) {
  table <- c(
    "signed integer overflow" = "signed-integer-overflow",
    "^negation of .* cannot be represented" = "signed-integer-overflow",
    "is outside the range of representable values" = "float-cast-overflow",
    "^shift exponent" = "shift-exponent",
    "^left shift of" = "shift-base",
    "integer divide by zero|^division by zero" = "integer-divide-by-zero",
    "^division of .* by -1 cannot be represented" = "signed-integer-overflow",
    "null pointer" = "null",
    "misaligned address" = "alignment",
    "out of bounds for type" = "bounds",
    "is not a valid value for type" = "bool-or-enum",
    "pointer overflow|applying (non-)?zero offset" = "pointer-overflow",
    "variable length array bound" = "vla-bound",
    "unreachable program point" = "unreachable",
    "nonnull|null pointer passed as argument" = "nonnull-attribute",
    "object has invalid vptr|vptr" = "vptr",
    "address .* with insufficient space" = "object-size",
    "control reached end of" = "return",
    "^implicit conversion" = "implicit-conversion",
    "unsigned integer overflow" = "unsigned-integer-overflow"
  )
  for (pattern in names(table)) {
    if (grepl(pattern, message)) {
      return(table[[pattern]])
    }
  }
  "undefined-behavior"
}

# ASan's bug type: "heap-buffer-overflow on address ..." gives
# heap-buffer-overflow, "attempting double-free on ..." double-free.
asan_kind <- function(message) {
  m <- sub("^attempting ", "", message)
  m <- sub("^requested allocation size.*", "allocation-size-too-big", m)
  sub("[ :(].*$", "", m)
}

frame_symbol_location <- function(frame) {
  f <- trimws(sub("\\s*\\(BuildId:[^)]*\\)\\s*$", "", frame))
  module <- regmatches(f, regexec("^(.*?)\\s*\\(([^()]*)\\)$", f))[[1L]]
  if (length(module) == 3L && grepl("\\+0x[0-9a-fA-F]+$", module[[3L]])) {
    return(list(symbol = trimws(module[[2L]]), location = module[[3L]], source = FALSE))
  }
  tokens <- strsplit(f, "[[:space:]]+")[[1L]]
  last <- utils::tail(tokens, 1L)
  if (length(tokens) >= 2L && grepl("/.*\\.[A-Za-z0-9]+(:[0-9]+)*$", last)) {
    return(list(
      symbol = paste(utils::head(tokens, -1L), collapse = " "),
      location = sub("(:[0-9]+)+$", "", last), source = TRUE
    ))
  }
  list(symbol = f, location = "", source = FALSE)
}

r_source_pattern <- "/(src/(main|appl|nmath|unix|extra/[^/]+|modules/[^/]+|library/[^/]+/src)/[^/]+)$"
package_source_pattern <- "/([A-Za-z][A-Za-z0-9.]*)/src/(.+)$"
runtime_pattern <- "libasan|libubsan|libclang_rt|/libsanitizer/|/compiler-rt/|sanitizer_common"
runtime_symbol <- "^(__asan|__ubsan|__sanitizer|__interceptor_|___interceptor_|_?_?interceptor_|wrap_)"
system_pattern <- "^/usr/include/|/bits/|_fortified\\.h|/sysdeps/|/csu/|libc\\.so|libm\\.so|ld-linux|/glibc"

# The top frame that is R's, as "<file>:<function>"; else the top frame of
# a package, as "package <pkg>: <file>:<function>"; else "no frame".
top_frame <- function(frames) {
  for (frame in frames) {
    p <- frame_symbol_location(frame)
    symbol <- sub("\\+0x[0-9a-fA-F]+$", "", p$symbol)
    if (grepl(runtime_symbol, symbol) || grepl(runtime_pattern, p$location)) next
    if (grepl(system_pattern, p$location)) next
    if (!p$source) {
      # An unsymbolized frame: the module tells where it is.
      if (grepl("libR\\.so", p$location)) return(paste0("libR.so:", symbol))
      if (grepl("libc|libm|ld-linux|libstdc|libgcc|libgfortran", p$location)) next
      return(paste0("module ", basename(sub("\\+0x.*$", "", p$location)), ":", symbol))
    }
    r <- regmatches(p$location, regexec(r_source_pattern, p$location))[[1L]]
    if (length(r)) {
      return(paste0(r[[2L]], ":", symbol))
    }
    k <- regmatches(p$location, regexec(package_source_pattern, p$location))[[1L]]
    if (length(k)) {
      return(sprintf("package %s: %s:%s", k[[2L]], basename(k[[3L]]), symbol))
    }
    return(paste0(basename(p$location), ":", symbol))
  }
  "no frame"
}

# Every report in a block of lines: its tool, kind, frames and text.
parse_reports <- function(lines) {
  if (!length(lines)) {
    return(list())
  }
  is_ub <- grepl(ubsan_pattern, lines)
  is_asan <- grepl(asan_pattern, lines)
  starts <- which(is_ub | is_asan)
  reports <- list()
  for (j in seq_along(starts)) {
    from <- starts[[j]]
    to <- if (j < length(starts)) starts[[j + 1L]] - 1L else length(lines)
    block <- lines[from:to]
    frames_at <- grep(frame_pattern, block)
    # The first contiguous run of frames is the stack of the report itself;
    # ASan's later stacks say where memory was allocated or freed.
    if (length(frames_at)) {
      gap <- which(diff(frames_at) != 1L)
      if (length(gap)) frames_at <- frames_at[seq_len(gap[[1L]])]
    }
    frames <- sub(frame_pattern, "\\2", block[frames_at])
    summary <- grep("^SUMMARY: [A-Za-z]+Sanitizer: ", block, value = TRUE)
    if (is_ub[[from]]) {
      message <- sub(ubsan_pattern, "\\3", lines[[from]])
      kind <- ubsan_kind(message)
      tool <- "UBSan"
      if (length(summary)) {
        s <- sub("^SUMMARY: UndefinedBehaviorSanitizer: (\\S+).*$", "\\1", summary[[1L]])
        if (!identical(s, "undefined-behavior") && grepl("^[a-z-]+$", s)) kind <- s
      }
    } else {
      message <- sub(asan_pattern, "\\1", lines[[from]])
      tool <- "ASan"
      kind <- asan_kind(message)
      if (length(summary)) {
        s <- sub("^SUMMARY: AddressSanitizer: (\\S+).*$", "\\1", summary[[1L]])
        if (grepl("^[A-Za-z-]+$", s)) kind <- s
      }
    }
    reports[[length(reports) + 1L]] <- list(
      tool = tool, kind = kind, frame = top_frame(frames),
      message = message, frames = frames, text = block
    )
  }
  reports
}

sanitizer_fingerprint <- function(harness, report) {
  sprintf("%s: sanitizer: %s: %s: %s", harness, report$tool, report$kind, report$frame)
}

# Lines a sanitizer writes that are not reports: LeakSanitizer would mean
# detect_leaks=0 did not take effect, so it is reported as a fault of the
# run rather than skipped.
sanitizer_misconfigured <- function(lines) {
  any(grepl("ERROR: LeakSanitizer", lines, fixed = TRUE))
}

# Exclusions: reports that are not R bugs, each with its citation.
# findings/sanitizer-exclusions.tsv has one row per excluded report: the
# fingerprint without its harness ("sanitizer: UBSan: ..."), the reason and
# where it is documented. An excluded report is counted in the summary and
# never fails a run.
read_sanitizer_exclusions <- function(path = file.path("findings", "sanitizer-exclusions.tsv")) {
  if (!file.exists(path)) {
    return(data.frame(fingerprint = character(), reason = character(), citation = character()))
  }
  x <- utils::read.delim(path,
    colClasses = "character", quote = "", comment.char = "", na.strings = character()
  )
  stopifnot(identical(names(x), c("fingerprint", "reason", "citation")))
  x
}
