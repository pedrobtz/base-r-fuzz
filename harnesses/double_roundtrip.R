# Target: double -> text -> double must return the same bits, through
# sprintf("%.17g") and through format(digits = 17), each parsed back with
# as.numeric().
#
# Oracle: 17 significant digits identify every double, so correctly rounded
# formatting and parsing always round trip. The C runtime's strtod() (from
# the oracle package) tells which side broke:
#   - format: R's text does not denote x, because strtod(text) != x;
#   - parse:  R reads its own text differently from strtod(text).
# Both sides can break at once, and then each gets its own line, since
# they are separate bugs. Either one is a finding, even when the two errors
# cancel and the round trip happens to hold.
#
# Every check runs on every input. The error has one line per failing
# check and side, "<check>: <side>: <input class>", and never the value,
# so that each line is a stable fingerprint. The value is in the
# artifact's bytes.
library(zufuzz)
library(oracle)
# Stage 9: platform_output() and platform_wrap() (harnesses/lib/platform.R).
local({
  file_arg <- grep("^--file=", commandArgs(FALSE), value = TRUE)
  lib <- file.path(dirname(sub("^--file=", "", file_arg[1L])), "lib", "platform.R")
  if (!length(file_arg) || !file.exists(lib)) lib <- file.path("harnesses", "lib", "platform.R")
  sys.source(lib, envir = globalenv())
})


same_double <- function(a, b) {
  identical(writeBin(a, raw()), writeBin(b, raw()))
}

# Input classes, so that one bug gives a handful of fingerprints and a
# second bug among them gets its own. The decade bands follow where
# decimal conversion changes regime: 10^22 is the largest exact power of
# ten, 2^53 (about 10^16) the end of exact integers.
input_class <- function(x) {
  a <- abs(x)
  if (a == 0) {
    return("zero")
  }
  if (a < .Machine$double.xmin) {
    return("subnormal")
  }
  if (a >= 1e308) {
    return("near DBL_MAX")
  }
  e <- floor(log10(a))
  band <- if (e <= -23) {
    "1e-308..1e-23"
  } else if (e <= -1) {
    "1e-22..1e-1"
  } else if (e <= 15) {
    "1e0..1e15"
  } else if (e <= 22) {
    "1e16..1e22"
  } else {
    "1e23..1e307"
  }
  paste("ordinary", band)
}

check_text <- function(name, text, x, conv = NULL) {
  reference <- c_strtod(text)
  ours <- suppressWarnings(as.numeric(text))
  # The reference is C's text where R's should be the same (%.17g).
  if (is.null(conv)) {
    platform_output(name, text, check = name, class = input_class(x))
  } else {
    platform_output(name, text, check = name, reference = c_snprintf(conv, x), class = input_class(x))
  }
  platform_output(paste("as.numeric of", name), ours, check = name, reference = reference, class = input_class(x))
  side <- c(
    if (is.na(reference) || !same_double(reference, x)) "format",
    if (!is.na(reference) && (is.na(ours) || !same_double(ours, reference))) "parse"
  )
  if (length(side)) paste(name, side, sep = ": ")
}

test_one_input <- function(data) {
  if (length(data) < 8L) {
    return(invisible())
  }
  x <- readBin(data[1:8], "double", size = 8L, endian = "little")
  if (!is.finite(x)) {
    return(invisible())
  }
  failed <- c(
    check_text("sprintf %.17g", sprintf("%.17g", x), x, "%.17g"),
    check_text("format digits=17", format(x, digits = 17), x)
  )
  if (length(failed)) {
    stop(errorCondition(
      paste(failed, input_class(x), sep = ": ", collapse = "\n"),
      class = "check_failure"
    ))
  }
}

fuzz(platform_wrap(test_one_input), engine = "none")
