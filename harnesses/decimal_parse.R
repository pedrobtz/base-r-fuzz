# Target: as.numeric() and the parser (str2lang() then eval(), since a
# sign is a unary operator) on numeric strings: decimals with long digit
# strings, many leading or trailing zeros, exponents near the ends of the
# range, cases halfway between two doubles, and hexadecimal constants.
#
# Oracle: the C runtime's strtod(), checked by exact decimal arithmetic
# (harnesses/lib/decimal.R) whenever R disagrees with it. glibc's and
# macOS's are correctly rounded. The UCRT's is not on strings of more
# than about 768 significant digits (a string just above a tie rounds as
# the tie, and some of 5000 digits are further off), and there the exact
# arithmetic picks the correctly rounded double near strtod()'s answer
# for the first 20 digits instead. Only when it finds none is the oracle
# reported, as "strtod: oracle". Since base-r-fuzz#20, oracle::c_strtod()
# gives strtod() at most 26 significant digits of a decimal and brackets
# longer ones exactly, because the strtod() of macOS aborts the process on
# some long strings next to a halfway point; that also takes the UCRT's
# long-string errors out of the oracle.
#
# On Windows the exact arithmetic checks strtod() on every decimal, not
# only where R disagrees with it: the UCRT rounds some short halfway
# cases away from even (28373004286549986328.125e-6), and R's own
# parser on arm64 gives the same wrong double (rbugs-4a), so on Windows
# arm64 the two agreed and the error went unseen until Stage 9 compared
# the platforms.
#
# Only strings in the syntax both sides document are tested: C99's
# strtod() and ?NumericConstants agree on decimals and on "0x" hex with an
# optional "." and "p" exponent, and both take a leading sign (the parser
# as a unary operator). "Inf", "NaN", "NA", the "L" and "i" suffixes and
# whitespace are left out. The input is the string, printable ASCII, at
# most 6000 bytes. Exact arithmetic checks the oracle on decimals only:
# hex strtod() is trusted.
#
# Every check runs on every input. The error has one line per failing
# check: "<check>: <how it is wrong>: <input class>". How: "NA" (R refuses
# the string), "NaN", "1 ulp" (the next double, DBL_MAX and Inf counting
# as adjacent) or "more than 1 ulp" (zero and Inf included). "oracle"
# means strtod() itself is not correctly rounded.
library(zufuzz)
library(oracle)
# Stage 9: platform_output() and platform_wrap() (harnesses/lib/platform.R).
local({
  file_arg <- grep("^--file=", commandArgs(FALSE), value = TRUE)
  lib <- file.path(dirname(sub("^--file=", "", file_arg[1L])), "lib", "platform.R")
  if (!length(file_arg) || !file.exists(lib)) lib <- file.path("harnesses", "lib", "platform.R")
  sys.source(lib, envir = globalenv())
})


# The shared helpers sit next to the harness, wherever it is run from.
local({
  file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
  lib <- file.path(if (length(file)) dirname(file[[1L]]) else "harnesses", "lib", "decimal.R")
  if (!file.exists(lib)) lib <- file.path("harnesses", "lib", "decimal.R")
  source(lib, local = globalenv())
})

same_double <- function(a, b) {
  identical(writeBin(a, raw()), writeBin(b, raw()))
}

syntax <- "^[+-]?(([0-9]+\\.?[0-9]*|\\.[0-9]+)([eE][+-]?[0-9]+)?|0[xX]([0-9a-fA-F]+\\.?[0-9a-fA-F]*|\\.[0-9a-fA-F]+)([pP][+-]?[0-9]+)?)$"

# The mantissa's digits from the first non-zero one to the last digit:
# what R_strtod accumulates.
significant_digits <- function(s) {
  hex <- grepl("^[+-]?0[xX]", s)
  m <- sub("^[+-]?(0[xX])?", "", s)
  m <- sub(if (hex) "[pP].*$" else "[eE].*$", "", m)
  m <- gsub(".", "", m, fixed = TRUE)
  nchar(sub("^0+", "", m))
}

# Input classes: hex or decimal, then where the value lands, then, for
# ordinary decimals, how many digits R accumulates (15 are exact in a
# double, 19 in x87's long double). A decimal of 309 digits or more is
# its own class whatever its value: R_strtod accumulates every digit, and
# 309 of them overflow a double.
input_class <- function(s, value) {
  hex <- grepl("^[+-]?0[xX]", s)
  n <- significant_digits(s)
  if (!hex && n >= 309L) {
    return("309+ digits")
  }
  a <- abs(value)
  range <- if (a == 0 && significant_digits(s) == 0L) {
    "zero"
  } else if (a < .Machine$double.xmin) {
    "subnormal"
  } else if (a >= 1e308) {
    "near DBL_MAX"
  } else {
    "ordinary"
  }
  if (hex) {
    return(paste("hex", range))
  }
  if (range != "ordinary") {
    return(range)
  }
  band <- if (n <= 15L) "1..15" else if (n <= 19L) "16..19" else "20..308"
  paste("ordinary", band, "digits")
}

how_wrong <- function(ours, reference) {
  if (is.nan(ours)) return("NaN")
  if (is.na(ours)) return("NA")
  a <- abs(ours)
  b <- abs(reference)
  adjacent <- sign(ours) == sign(reference) &&
    (is.finite(a) || is.finite(b)) &&
    same_double(next_up(min(a, b)), max(a, b))
  if (adjacent) "1 ulp" else "more than 1 ulp"
}

r_parse <- function(s) {
  tryCatch(eval(str2lang(s), baseenv()), error = function(e) NA_real_, warning = function(w) NA_real_)
}

ucrt <- .Platform$OS.type == "windows"

test_one_input <- function(data) {
  if (!length(data) || length(data) > 6000L || any(data > as.raw(0x7e)) || any(data < as.raw(0x20))) {
    return(invisible())
  }
  s <- rawToChar(data)
  if (!grepl(syntax, s, perl = TRUE)) {
    return(invisible())
  }
  reference <- c_strtod(s)
  if (is.na(reference)) {
    return(invisible())
  }
  ours <- c(
    "as.numeric" = suppressWarnings(as.numeric(s)),
    "parse" = r_parse(s)
  )
  # Recorded on the way out, with the reference as corrected below.
  on.exit(for (out in names(ours)) {
    platform_output(out, ours[[out]],
      check = c(out, "as.numeric and parse", "strtod"),
      reference = reference, class = input_class(s, reference)
    )
  })
  wrong <- vapply(ours, function(v) is.na(v) || !same_double(v, reference), NA)
  # The UCRT's strtod() is checked even where R agrees with it: it rounds
  # some short halfway cases away from even, and so does R on Windows
  # arm64 (rbugs-4a), which then went unseen (Stage 9).
  if (!any(wrong) && !ucrt) {
    return(invisible())
  }
  # Who is right? Only asked on a disagreement: it costs about a
  # millisecond. A wrong strtod() is replaced by its correctly rounded
  # neighbour, and R checked against that.
  exact <- dec_parse(sub("^[+-]", "", s))
  oracle_ok <- TRUE
  if (!is.null(exact) && !dec_rounds_to(exact, abs(reference))) {
    # Two doubles either side of strtod()'s answer and of its answer for
    # the first 20 digits, which is within an ulp of the right one.
    near <- function(y) {
      out <- y
      for (i in 1:2) {
        low <- out[[1L]]
        high <- out[[length(out)]]
        out <- c(if (low > 0) next_down(low), out, if (is.finite(high)) next_up(high))
      }
      out
    }
    short <- c_strtod(dec_format(dec(exact$d[seq_len(min(20L, length(exact$d)))], exact$e)))
    candidates <- unique(c(near(abs(reference)), if (!is.na(short)) near(short)))
    right <- Filter(function(y) dec_rounds_to(exact, y), candidates)
    oracle_ok <- length(right) == 1L
    if (oracle_ok) {
      reference <- (if (startsWith(s, "-")) -1 else 1) * right[[1L]]
      wrong <- vapply(ours, function(v) is.na(v) || !same_double(v, reference), NA)
    }
  }
  if (oracle_ok && !any(wrong)) {
    return(invisible())
  }
  class <- input_class(s, reference)
  # as.numeric() and the parser share R_strtod: when both are wrong the
  # same way that is one line, and a difference between them is two.
  checks <- names(ours)[wrong]
  if (all(wrong) && (same_double(ours[[1L]], ours[[2L]]) || all(is.nan(ours)))) {
    checks <- "as.numeric and parse"
  }
  failed <- if (!oracle_ok) {
    paste("strtod", "oracle", class, sep = ": ")
  } else {
    vapply(checks, function(check) {
      value <- if (check %in% names(ours)) ours[[check]] else ours[[1L]]
      paste(check, how_wrong(value, reference), class, sep = ": ")
    }, "")
  }
  stop(errorCondition(paste(failed, collapse = "\n"), class = "check_failure"))
}

fuzz(platform_wrap(test_one_input), engine = "none")
