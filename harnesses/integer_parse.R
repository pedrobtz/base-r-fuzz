# Target: as.integer() on strings: decimal integers and fractions,
# scientific notation, hexadecimal with and without a binary exponent,
# the special values, values near +-2^31, white space around them, and
# strings that are none of these.
#
# Oracle: what ?as.integer and ?double document, with the double from
# the C runtime's strtod() (oracle::c_strtod()):
#   - ?double: "Character strings containing optional whitespace
#     followed by either a decimal representation or a hexadecimal
#     representation (starting with 0x or 0X) can be converted, as can
#     special values such as "NA", "NaN", "Inf" and "infinity",
#     irrespective of case." The syntax is that of ?NumericConstants:
#     decimal constants are "a non-empty sequence of digits possibly
#     containing a period", hex constants "0x" and a non-empty sequence
#     of hex digits (here: with at least one digit, as in C99), and an
#     exponent is a letter, an optional sign and "a non-empty sequence
#     of digits". A sign may lead. R also allows trailing white space.
#   - ?as.integer: "Non-integral numeric values are truncated towards
#     zero", and "Real values larger in modulus than the largest integer
#     are coerced to NA". The string is read as a double first, so the
#     truncation is of the double nearest the string. NaN and NA give
#     NA, as as.integer(NaN) does.
# No help page promises a warning, but R gives one for a string that is
# not a number and for a value out of range ("NAs introduced by coercion
# to integer range"), and none for NaN and in-range values; the harness
# checks that. It is not checked for "NA", which ?double counts as
# convertible but R warns on, nor for blank strings, which R makes NA
# silently on purpose (coerce.c tests isBlankString() before parsing).
#
# The value check says which side broke: "syntax" when R reads a string
# as a number and the syntax above does not (or the reverse), "rounding"
# when both read it but as.numeric() is not strtod()'s double (Stage 2's
# bugs, r-bugs#4, #6, #7), "convert" when as.numeric() is right and
# as.integer() is still wrong.
#
# Input: the string, ASCII, white space limited to the six of C's
# isspace() (others depend on the locale). At most 200 bytes, so that
# the UCRT's strtod() is correctly rounded.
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

same_double <- function(a, b) {
  identical(writeBin(a, raw()), writeBin(b, raw()))
}

ws <- "[ \t\n\v\f\r]*"
decimal <- "[+-]?([0-9]+\\.?[0-9]*|\\.[0-9]+)([eE][+-]?[0-9]+)?"
hex <- "[+-]?0[xX]([0-9a-fA-F]+\\.?[0-9a-fA-F]*|\\.[0-9a-fA-F]+)([pP][+-]?[0-9]+)?"
special <- "[+-]?([nN][aA][nN]|[iI][nN][fF]([iI][nN][iI][tT][yY])?)"

# The documented reading of a string: list(kind, core, double). kind is
# "decimal", "hex", "special", "NA" or "invalid"; double is the value
# (NA_real_ for "NA" and "invalid").
reference <- function(s) {
  core <- sub(paste0(ws, "$"), "", sub(paste0("^", ws), "", s))
  full <- function(re) grepl(paste0("^", re, "$"), core, perl = TRUE)
  if (full(decimal)) {
    list(kind = "decimal", core = core, double = c_strtod(core))
  } else if (full(hex)) {
    list(kind = "hex", core = core, double = c_strtod(core))
  } else if (full(special)) {
    negative <- startsWith(core, "-")
    v <- if (grepl("[nN][aA][nN]", core)) NaN else if (negative) -Inf else Inf
    list(kind = "special", core = core, double = v)
  } else if (identical(core, "NA")) {
    list(kind = "NA", core = core, double = NA_real_)
  } else {
    list(kind = "invalid", core = core, double = NA_real_)
  }
}

# The integer ?as.integer gives for a double.
truncated <- function(v) {
  if (is.na(v) || v >= 2^31 || v <= -2^31) NA_integer_ else as.integer(trunc(v))
}

input_class <- function(ref) {
  v <- ref$double
  if (ref$kind == "invalid" && grepl("^[+-]?0[xX]", ref$core)) {
    return("invalid hex")
  }
  if (ref$kind %in% c("special", "NA", "invalid")) {
    return(ref$kind)
  }
  near <- !is.na(v) && abs(v) >= 2^31 - 2 && abs(v) < 2^31 + 2
  kind <- if (ref$kind == "hex") {
    if (grepl("[pP]", ref$core)) "hex with exponent" else "hex"
  } else if (grepl("[eE]", ref$core)) {
    "scientific"
  } else if (grepl(".", ref$core, fixed = TRUE)) {
    "decimal fraction"
  } else {
    "decimal integer"
  }
  if (near) {
    paste(kind, "near +-2^31")
  } else if (!is.na(v) && abs(v) >= 2^31) {
    paste(kind, "out of range")
  } else {
    kind
  }
}

# The value and the warnings of one call.
with_warnings <- function(expr) {
  warnings <- character()
  value <- withCallingHandlers(expr, warning = function(w) {
    warnings <<- c(warnings, conditionMessage(w))
    invokeRestart("muffleWarning")
  })
  list(value = value, warnings = warnings)
}

test_one_input <- function(data) {
  if (length(data) > 200L || any(data == as.raw(0L)) || any(as.integer(data) > 0x7fL)) {
    return(invisible())
  }
  s <- rawToChar(data)
  ref <- reference(s)
  expected <- truncated(ref$double)
  ours <- with_warnings(as.integer(s))
  as_double <- suppressWarnings(as.numeric(s))
  platform_output("as.integer", ours, check = c("as.integer", "as.integer warning"), reference = expected, class = input_class(ref))
  platform_output("as.numeric", as_double, check = "as.integer", reference = ref$double, class = input_class(ref))

  reads <- function(v) !(is.na(v) && !is.nan(v))
  side <- if (reads(as_double) != (ref$kind %in% c("decimal", "hex", "special"))) {
    "syntax"
  } else if (!is.na(ref$double) && !same_double(as_double, ref$double)) {
    "rounding"
  } else {
    "convert"
  }
  want_warning <- is.na(expected) && !(ref$kind == "special" && is.nan(ref$double))

  failed <- c(
    if (!identical(ours$value, expected)) paste("as.integer", side, sep = ": "),
    if (ref$kind != "NA" && nzchar(ref$core) && (length(ours$warnings) > 0L) != want_warning) {
      paste("as.integer warning", if (want_warning) "missing" else "spurious", sep = ": ")
    },
    # A vector converts element by element.
    if (!identical(suppressWarnings(as.integer(c(s, "1", s))), c(ours$value, 1L, ours$value))) {
      "as.integer vector: elements"
    }
  )
  if (length(failed)) {
    stop(errorCondition(
      paste(failed, input_class(ref), sep = ": ", collapse = "\n"),
      class = "check_failure"
    ))
  }
}

fuzz(platform_wrap(test_one_input), engine = "none")
