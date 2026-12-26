# Target: the formatting of integers:
#   - sprintf() with one %d, %i, %o, %x or %X conversion, fuzzed flags,
#     width and precision;
#   - formatC(format = "d") with fuzzed flags, width, big.mark and
#     big.interval;
#   - format() of one integer and of two, with width, big.mark and
#     big.interval.
#
# Oracle: the C runtime's snprintf() (oracle::c_snprintf_int()) for the
# digits, and the help pages for the rest:
#   - ?sprintf: it "is a wrapper for the system sprintf C-library
#     function", and "R's special values (NA, Inf, -Inf and NaN) are
#     handled correctly": NA_integer_ is expected as "NA", whole, padded
#     to the width (left with "-"). The padding may be zeros under the
#     "0" flag ("For characters, this zero-pads on some platforms and is
#     ignored on others"), and a " " flag may add its space. "#" is left
#     out of %d and %i, where C leaves it undefined.
#   - ?formatC: width is "the total field width"; flag "-" "does left
#     adjustment", "+" "ensures a sign in all cases", " ": "if the first
#     character is not a sign, the space character " " will be used
#     instead"; big.mark is "used as mark between every big.interval
#     decimals before (hence big) the decimal point". So the expected
#     text is the sign, the digits with a mark between each group of
#     big.interval from the right, padded with blanks to the width. With
#     the "0" flag and a big.mark the help does not say whether the zeros
#     are digits, so that pair is not checked. NA is "NA", padded.
#   - ?format: width is "the minimum field width"; numeric values are
#     "right-justified to a common width"; big.mark as in ?formatC.
#
# The side is "padding" when R's text and the expected text differ only
# in blanks, "text" otherwise.
#
# Input: 13 bytes. 1-4 and 5-8 two little-endian ints (INT_MIN is NA);
# 9 the sprintf() conversion; 10 the flags, a bit each for "-+ #0";
# 11 the width (0 for none, to 31); 12 the precision (0 to 15, or none);
# 13 big.mark and big.interval.
#
# Stage 9 (platforms compared, scripts/compare.R): sprintf() of NA under
# the "0" or " " flag is marked documented: R prints NA as a string, and
# ?sprintf says the "0" flag "For characters ... zero-pads on some
# platforms and is ignored on others" (macOS pads "00NA", Linux and
# Windows "  NA").
#
# Every check runs on every input. The error has one line per failing
# check, "<check>: <side>: <input class>", and never the value.
library(zufuzz)
library(oracle)
# Stage 9: platform_output() and platform_wrap() (harnesses/lib/platform.R).
local({
  file_arg <- grep("^--file=", commandArgs(FALSE), value = TRUE)
  lib <- file.path(dirname(sub("^--file=", "", file_arg[1L])), "lib", "platform.R")
  if (!length(file_arg) || !file.exists(lib)) lib <- file.path("harnesses", "lib", "platform.R")
  sys.source(lib, envir = globalenv())
})


local({
  file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
  lib <- file.path(if (length(file)) dirname(file[[1L]]) else "harnesses", "lib", "int32.R")
  if (!file.exists(lib)) lib <- file.path("harnesses", "lib", "int32.R")
  source(lib, local = globalenv())
})

conversions <- c("d", "i", "o", "x", "X")
flag_chars <- c("-", "+", " ", "#", "0")
marks <- c("", "", "", "", ",", " ", "'", "_")
intervals <- c(3L, 3L, 3L, 1L, 2L, 4L)

decode <- function(data) {
  b <- as.integer(data[9:13])
  precision <- b[[4L]] %% 17L
  list(
    x = read_int32(data[1:4]),
    y = read_int32(data[5:8]),
    conv = conversions[[b[[1L]] %% 5L + 1L]],
    flags = flag_chars[bitwAnd(b[[2L]], bitwShiftL(1L, 0:4)) != 0L],
    width = b[[3L]] %% 32L,
    precision = if (precision == 16L) NA_integer_ else precision,
    big.mark = marks[[b[[5L]] %% 8L + 1L]],
    big.interval = intervals[[(b[[5L]] %/% 8L) %% 6L + 1L]]
  )
}

pad <- function(text, width, left = FALSE) {
  n <- nchar(text)
  if (n >= width) {
    return(text)
  }
  if (left) paste0(text, strrep(" ", width - n)) else paste0(strrep(" ", width - n), text)
}

# Digits with a mark between every `interval` of them, from the right.
group <- function(digits, mark, interval) {
  if (!nzchar(mark)) {
    return(digits)
  }
  d <- rev(strsplit(digits, "", fixed = TRUE)[[1L]])
  chunks <- split(d, (seq_along(d) - 1L) %/% interval)
  pieces <- vapply(rev(chunks), function(ch) paste(rev(ch), collapse = ""), "")
  paste(pieces, collapse = mark)
}

# The sign and the digits of x, as formatC() and format() show them.
marked <- function(x, mark, interval, sign_flag = "") {
  digits <- formatC_digits(x)
  sign <- if (x < 0) "-" else sign_flag
  paste0(sign, group(digits, mark, interval))
}
formatC_digits <- function(x) c_snprintf_int("%d", abs(x))

side_of <- function(ours, want) {
  if (identical(gsub(" ", "", ours, fixed = TRUE), gsub(" ", "", want, fixed = TRUE))) "padding" else "text"
}

check_sprintf <- function(x, spec) {
  flags <- spec$flags
  if (spec$conv %in% c("d", "i")) flags <- setdiff(flags, "#")
  fmt <- paste0(
    "%", paste(flags, collapse = ""), if (spec$width > 0L) spec$width,
    if (!is.na(spec$precision)) paste0(".", spec$precision), spec$conv
  )
  family <- switch(spec$conv, d = , i = "%d", o = "%o", x = , X = "%x")
  name <- paste("sprintf", family)
  ours <- sprintf(fmt, x)
  # Stage 9: NA is printed as a string, and ?sprintf says the "0" flag
  # "For characters ... zero-pads on some platforms and is ignored on
  # others" (macOS pads with zeros); the " " flag's space likewise.
  na_doc <- if (is.na(x) && (("0" %in% flags && !"-" %in% flags) || " " %in% flags)) {
    "?sprintf: the 0 flag on a string zero-pads on some platforms"
  }
  platform_output(name, ours, check = name, reference = if (!is.na(x)) c_snprintf_int(fmt, x), class = int_class(x), documented = na_doc)
  if (is.na(x)) {
    # "NA" whole; blanks (or zeros under "0") on the left, or blanks on
    # the right under "-"; one more blank allowed under " ".
    left <- "-" %in% flags
    pattern <- if (left) "^ ?NA *$" else if ("0" %in% flags) "^[ 0]*NA$" else "^ *NA$"
    lengths <- max(spec$width, 2L)
    if (" " %in% flags) lengths <- c(lengths, max(spec$width, 3L))
    ok <- grepl(pattern, ours) && nchar(ours) %in% lengths
    if (!ok) paste(name, if (grepl("NA", ours, fixed = TRUE)) "padding" else "text", sep = ": ")
  } else {
    want <- c_snprintf_int(fmt, x)
    if (!identical(ours, want)) paste(name, side_of(ours, want), sep = ": ")
  }
}

check_formatC <- function(x, spec) {
  flags <- setdiff(spec$flags, "#")
  width <- max(spec$width, 1L)
  left <- "-" %in% flags
  mark <- spec$big.mark
  if (nzchar(mark) && "0" %in% flags) {
    return(NULL)
  }
  ours <- formatC(x, width = width, flag = paste(flags, collapse = ""), format = "d",
    big.mark = mark, big.interval = spec$big.interval)
  want <- if (is.na(x)) {
    pad("NA", width, left)
  } else if (!nzchar(mark)) {
    c_snprintf_int(paste0("%", paste(flags, collapse = ""), width, "d"), x)
  } else {
    sign_flag <- if ("+" %in% flags) "+" else if (" " %in% flags) " " else ""
    pad(marked(x, mark, spec$big.interval, sign_flag), width, left)
  }
  name <- if (nzchar(mark)) "formatC big.mark" else "formatC"
  platform_output(name, ours, check = name, reference = want, class = int_class(x))
  if (!identical(ours, want)) paste(name, side_of(ours, want), sep = ": ")
}

shown <- function(x, mark, interval) if (is.na(x)) "NA" else marked(x, mark, interval)

check_format <- function(x, y, spec) {
  mark <- spec$big.mark
  interval <- spec$big.interval
  width <- if (spec$width > 0L) spec$width else NULL
  name <- if (nzchar(mark)) "format big.mark" else "format"
  one <- format(x, width = width, big.mark = mark, big.interval = interval)
  want_one <- pad(shown(x, mark, interval), spec$width)
  pair <- format(c(x, y), width = width, big.mark = mark, big.interval = interval)
  texts <- c(shown(x, mark, interval), shown(y, mark, interval))
  want_pair <- vapply(texts, pad, "", width = max(spec$width, nchar(texts)), USE.NAMES = FALSE)
  platform_output(name, one, check = name, reference = want_one, class = int_class(x))
  platform_output(paste(name, "pair"), pair, check = name, reference = want_pair, class = int_class(x))
  c(
    if (!identical(one, want_one)) paste(name, side_of(one, want_one), sep = ": "),
    if (!identical(pair, want_pair)) {
      paste(paste(name, "pair"), side_of(paste(pair, collapse = "|"), paste(want_pair, collapse = "|")), sep = ": ")
    }
  )
}

test_one_input <- function(data) {
  if (length(data) < 13L) {
    return(invisible())
  }
  spec <- decode(data)
  x <- spec$x
  failed <- c(
    check_sprintf(x, spec),
    check_formatC(x, spec),
    check_format(x, spec$y, spec)
  )
  if (length(failed)) {
    stop(errorCondition(
      paste(failed, int_class(x), sep = ": ", collapse = "\n"),
      class = "check_failure"
    ))
  }
}

fuzz(platform_wrap(test_one_input), engine = "none")
