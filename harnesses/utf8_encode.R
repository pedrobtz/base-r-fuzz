# Target: intToUtf8() over code point vectors with surrogates, zero, past
# U+10FFFF, negative values and NA, with multiple = TRUE/FALSE and
# allow_surrogate_pairs = TRUE/FALSE.
#
# Oracle: the UTF-8 encoder in the oracle package (Unicode 16.0,
# Table 3-6), and what ?intToUtf8 documents:
#   - "Invalid and NA inputs are mapped to NA output": for one string, any
#     invalid element makes the whole result NA; with multiple = TRUE,
#     that element. Invalid means negative, a surrogate (U+D800..U+DFFF,
#     "mapped to NA" by default) or past U+10FFFF ("there will never be
#     valid code points larger than 0x10FFFF").
#   - "For output to a single character string 0 is silently omitted:
#     otherwise 0 is mapped to \"\"".
#   - allow_surrogate_pairs = TRUE combines a high surrogate followed by
#     a low one, "with unmatched surrogate values still treated as NA";
#     it is "Only supported for multiple = FALSE" and otherwise ignored
#     with a warning.
#   - "Non-integral numeric values are truncated to integers."
#   - "The Encoding of a non-NA return value is declared as UTF-8", and
#     ?Encoding: "ASCII strings will never be marked with a declared
#     encoding".
# And utf8ToInt() must give back the code points intToUtf8() was given.
#
# Every check runs on every input. Each failing check gives one line,
# "<check>: <what went wrong>: <input class>", never the value.
library(zufuzz)
library(oracle)
# Stage 9: platform_output() and platform_wrap() (harnesses/lib/platform.R).
local({
  file_arg <- grep("^--file=", commandArgs(FALSE), value = TRUE)
  lib <- file.path(dirname(sub("^--file=", "", file_arg[1L])), "lib", "platform.R")
  if (!length(file_arg) || !file.exists(lib)) lib <- file.path("harnesses", "lib", "platform.R")
  sys.source(lib, envir = globalenv())
})


is_high <- function(cp) !is.na(cp) & cp >= 0xD800 & cp <= 0xDBFF
is_low <- function(cp) !is.na(cp) & cp >= 0xDC00 & cp <= 0xDFFF
is_scalar <- function(cp) !is.na(cp) & cp >= 0 & cp <= 0x10FFFF & !is_high(cp) & !is_low(cp)

# Combines each high surrogate followed by a low one, left to right.
# Returns the code points, or NULL when a surrogate is left unmatched.
combine_pairs <- function(cp) {
  out <- integer()
  i <- 1L
  while (i <= length(cp)) {
    if (is_high(cp[i]) && i < length(cp) && is_low(cp[i + 1L])) {
      out <- c(out, 0x10000L + (cp[i] - 0xD800L) * 1024L + (cp[i + 1L] - 0xDC00L))
      i <- i + 2L
    } else if (is_high(cp[i]) || is_low(cp[i])) {
      return(NULL)
    } else {
      out <- c(out, cp[i])
      i <- i + 1L
    }
  }
  out
}

# The coarse class of a code point vector: the first that applies.
cp_class <- function(cp) {
  if (!length(cp)) {
    return("empty")
  }
  if (anyNA(cp)) {
    return("NA")
  }
  if (any(cp < 0)) {
    return("negative")
  }
  if (any(cp > 0x10FFFF)) {
    return("> U+10FFFF")
  }
  if (any(is_high(cp) | is_low(cp))) {
    return(if (is.null(combine_pairs(cp))) "lone surrogate" else "surrogate pair")
  }
  if (any(cp == 0)) {
    return("zero")
  }
  if (any(is_noncharacter(cp))) {
    return("noncharacter")
  }
  if (any(cp == 0xFEFF)) {
    return("BOM")
  }
  c("ASCII", "valid 2-byte", "valid 3-byte", "valid 4-byte")[[
    max(findInterval(cp, c(0, 0x80, 0x800, 0x10000)))
  ]]
}

# The single string intToUtf8() should give for cp: NULL for NA.
one_string <- function(cp) {
  if (is.null(cp) || !all(is_scalar(cp))) {
    return(NULL)
  }
  utf_encode_string(cp[cp != 0L])
}

attempt <- function(f) {
  tryCatch(f(), error = function(e) structure("error", class = "failed"))
}
failed <- function(x) inherits(x, "failed")

mark_of <- function(bytes) if (any(bytes >= as.raw(0x80))) "UTF-8" else "unknown"

# Compares one string result with the expected bytes (NULL for NA).
compare_one <- function(got, want) {
  if (failed(got)) {
    return("error")
  }
  if (!is.character(got) || length(got) != 1L) {
    return("not one string")
  }
  if (is.null(want)) {
    return(if (!is.na(got)) "not NA for invalid")
  }
  if (is.na(got)) {
    return("NA for valid")
  }
  if (!identical(charToRaw(got), want)) {
    return("wrong bytes")
  }
  if (!identical(Encoding(got), mark_of(want))) {
    return("wrong encoding mark")
  }
  NULL
}

compare_multiple <- function(got, cp) {
  if (failed(got)) {
    return("error")
  }
  if (!is.character(got) || length(got) != length(cp)) {
    return("wrong length")
  }
  want <- lapply(cp, function(c) if (identical(c, 0L)) raw() else one_string(c))
  bad_na <- is.na(got) != vapply(want, is.null, NA)
  if (any(bad_na & is.na(got))) {
    return("NA for valid")
  }
  if (any(bad_na)) {
    return("not NA for invalid")
  }
  ok <- !is.na(got)
  if (!identical(lapply(got[ok], charToRaw), want[ok])) {
    return("wrong bytes")
  }
  if (!identical(Encoding(got[ok]), vapply(want[ok], mark_of, ""))) {
    return("wrong encoding mark")
  }
  NULL
}

test_one_input <- function(data) {
  cp <- readBin(data, "integer", length(data) %/% 4L, size = 4L, endian = "little")
  fail <- character()
  add <- function(check, what) if (length(what)) fail <<- c(fail, paste0(check, ": ", what))
  out <- function(check, value) platform_output(check, value, check = check, class = cp_class(cp))

  out("intToUtf8", attempt(function() intToUtf8(cp)))
  out("intToUtf8 multiple", attempt(function() intToUtf8(cp, multiple = TRUE)))
  out("intToUtf8 allow_surrogate_pairs", attempt(function() intToUtf8(cp, allow_surrogate_pairs = TRUE)))

  add("intToUtf8", compare_one(attempt(function() intToUtf8(cp)), one_string(cp)))

  add("intToUtf8 multiple", compare_multiple(attempt(function() intToUtf8(cp, multiple = TRUE)), cp))

  add(
    "intToUtf8 allow_surrogate_pairs",
    compare_one(attempt(function() intToUtf8(cp, allow_surrogate_pairs = TRUE)), one_string(combine_pairs(cp)))
  )

  # Ignored, with a warning, when multiple = TRUE.
  warned <- FALSE
  got <- attempt(function() {
    withCallingHandlers(
      intToUtf8(cp, multiple = TRUE, allow_surrogate_pairs = TRUE),
      warning = function(w) {
        warned <<- TRUE
        invokeRestart("muffleWarning")
      }
    )
  })
  add("intToUtf8 multiple allow_surrogate_pairs", compare_multiple(got, cp))
  if (!warned) add("intToUtf8 multiple allow_surrogate_pairs", "no warning")

  # Doubles with a fraction are truncated; past the integer range they
  # are NA (with a warning, which is not checked).
  d <- as.double(cp) + 0.5
  truncated <- suppressWarnings(as.integer(trunc(d)))
  add(
    "intToUtf8 double",
    compare_one(attempt(function() suppressWarnings(intToUtf8(d))), one_string(truncated))
  )

  if (!is.null(one_string(cp))) {
    back <- attempt(function() utf8ToInt(intToUtf8(cp)))
    if (failed(back) || !identical(back, cp[cp != 0L])) {
      add("utf8ToInt(intToUtf8())", if (failed(back)) "error" else "not the code points")
    }
  }

  if (length(fail)) {
    stop(errorCondition(
      paste(fail, cp_class(cp), sep = ": ", collapse = "\n"),
      class = "check_failure"
    ))
  }
}

fuzz(platform_wrap(test_one_input), engine = "none")
