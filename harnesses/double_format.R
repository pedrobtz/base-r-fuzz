# Target: R's own formatting of doubles, against the C runtime's
# snprintf() on the same format:
#   - sprintf("%.17g"), and sprintf() with a fuzzed %e, %E, %f, %g or %G
#     conversion (flags, width and precision from the input);
#   - sprintf("%a"), by value, since C libraries differ in how they
#     normalise hex digits;
#   - format(x, digits = 17), against the C format of the same shape:
#     "%.<d>e" when R chose scientific notation with d decimals, "%.<d>f"
#     when it chose fixed;
#   - formatC() with the same conversion, flags, width and precision;
#   - deparse() with control "digits17" and "hexNumeric", and dput(),
#     which must round trip to the same bits through the parser.
#
# Oracle: snprintf() from the oracle package, compiled against the C
# runtime, so neither trio (R's printf on Windows) nor R_strtod is
# involved. C requires correctly rounded digits only up to DECIMAL_DIG
# significant digits (17 for double; more where long double is wider),
# and past that only a value between the two 17-digit neighbours of x. A
# conversion showing at most 17 significant digits must match snprintf()
# exactly; a longer one must lie within those bounds, checked with exact
# decimal arithmetic (harnesses/lib/decimal.R).
#
# The round trip checks say which side broke, as in double_roundtrip:
# "format" when strtod() of R's text is not x, "parse" when R reads that
# text differently from strtod().
#
# Input: 12 bytes. 1-8 a little-endian double; 9 the conversion; 10 the
# precision (0 to 40, or none); 11 the flags, a bit each for "-+ #0";
# 12 the width (0, none, to 31).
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

# The classes of double_roundtrip.R.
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

conversions <- c("e", "E", "f", "g", "G")
flag_chars <- c("-", "+", " ", "#", "0")

decode_spec <- function(data) {
  b <- as.integer(data[9:12])
  precision <- b[[2L]] %% 42L
  list(
    conv = conversions[[b[[1L]] %% 5L + 1L]],
    precision = if (precision == 41L) NA_integer_ else precision,
    flags = paste(flag_chars[bitwAnd(b[[3L]], bitwShiftL(1L, 0:4)) != 0L], collapse = ""),
    width = b[[4L]] %% 32L
  )
}

spec_format <- function(spec, width = spec$width) {
  paste0(
    "%", spec$flags, if (width > 0L) width,
    if (!is.na(spec$precision)) paste0(".", spec$precision), spec$conv
  )
}

# How many significant digits a conversion shows: what C rounds
# correctly. For %f it is counted on C's own text.
shown_digits <- function(conv, precision, c_text) {
  p <- if (is.na(precision)) 6L else precision
  switch(tolower(conv),
    e = p + 1L,
    g = max(p, 1L),
    f = {
      m <- gsub("[^0-9]", "", sub("^[^0-9]*", "", c_text))
      nchar(sub("^0+", "", m))
    }
  )
}

# R's text against C's for x, given the number of significant digits
# shown: equal up to 17, within the 17-digit neighbours past that.
digits_ok <- function(r_text, c_text, x, shown) {
  if (identical(r_text, c_text)) {
    return(TRUE)
  }
  if (shown <= 17L || x == 0) {
    return(FALSE)
  }
  sign_of <- function(t) substr(sub("^ +", "", t), 1L, 1L) == "-"
  d <- dec_parse(r_text)
  if (is.null(d) || sign_of(r_text) != sign_of(c_text)) {
    return(FALSE)
  }
  exact <- dec_exact(x)
  lower <- dec(exact$d[seq_len(min(17L, length(exact$d)))], exact$e)
  upper <- dec_add(lower, dec(1L, exact$e - 16L))
  dec_cmp(d, lower) >= 0L && dec_cmp(d, upper) <= 0L
}

check_spec <- function(name, r_text, x, spec, width = spec$width) {
  c_text <- c_snprintf(spec_format(spec, width), x)
  ok <- digits_ok(r_text, c_text, x, shown_digits(spec$conv, spec$precision, c_text))
  platform_output(name, r_text,
    check = name, reference = c_text, class = input_class(x),
    documented = if (ok && !identical(r_text, c_text)) "C 7.21.6.1: digits past 17 between the 17-digit neighbours"
  )
  if (!ok) {
    paste(name, "digits", sep = ": ")
  }
}

# format(digits = 17) against the C format of the shape R chose.
check_format <- function(x) {
  if (x == 0) {
    # R prints -0 as "0", by design.
    return(NULL)
  }
  r_text <- format(x, digits = 17L)
  m <- regmatches(r_text, regexec("^-?[0-9]+(?:\\.([0-9]+))?(e[+-][0-9]+)?$", r_text, perl = TRUE))[[1L]]
  if (!length(m)) {
    return("format digits=17: shape")
  }
  spec <- list(
    conv = if (nzchar(m[[3L]])) "e" else "f",
    precision = nchar(m[[2L]]), flags = "", width = 0L
  )
  check_spec("format digits=17", r_text, x, spec)
}

# Text that should denote x: which side breaks, as in double_roundtrip.
check_round_trip <- function(name, text, x) {
  reference <- c_strtod(text)
  ours <- tryCatch(eval(str2lang(text), baseenv()), error = function(e) NA_real_)
  # Stage 9: hexNumeric writes %a, whose form ?sprintf leaves open ("The
  # format is not uniquely defined"; "The treatment of denormalized (aka
  # 'subnormal') numbers is very platform-dependent").
  hex_doc <- if (grepl("hexNumeric", name, fixed = TRUE) &&
    (abs(x) < .Machine$double.xmin || grepl("0x[2-9a-f]", text))) {
    "?sprintf: the form of %a is not uniquely defined, subnormals very platform-dependent"
  }
  platform_output(name, text, check = name, class = input_class(x), documented = hex_doc)
  platform_output(paste("parse of", name), ours, check = name, reference = reference, class = input_class(x))
  side <- c(
    if (is.na(reference) || !same_double(reference, x)) "format",
    if (!is.na(reference) && (!is.double(ours) || length(ours) != 1L ||
      is.na(ours) || !same_double(ours, reference))) "parse"
  )
  if (length(side)) paste(name, side, sep = ": ")
}

test_one_input <- function(data) {
  if (length(data) < 12L) {
    return(invisible())
  }
  x <- readBin(data[1:8], "double", size = 8L, endian = "little")
  if (!is.finite(x)) {
    return(invisible())
  }
  spec <- decode_spec(data)
  family <- tolower(spec$conv)
  digits <- if (is.na(spec$precision)) 6L else spec$precision
  # formatC() turns width 0 into "digits" and then refuses width 0.
  width_c <- max(spec$width, 1L)
  spec_c <- spec
  spec_c$precision <- digits

  hex <- sprintf("%a", x)
  # C (7.21.6.1) leaves the hex digits of %a to the implementation, but
  # for a normalised x the digit before the point must not be 0.
  platform_output("sprintf %a", hex,
    check = "sprintf %a", class = input_class(x),
    documented = if (abs(x) < .Machine$double.xmin || grepl("^-?0x[1-9a-f]", hex)) "C 7.21.6.1: %a digits are implementation-defined"
  )
  deparsed <- deparse(x, control = "digits17")
  dput_text <- utils::capture.output(dput(x, control = "digits17"))
  platform_output("dput digits17", dput_text, check = "dput digits17", class = input_class(x))

  failed <- c(
    check_spec("sprintf %.17g", sprintf("%.17g", x), x, list(conv = "g", precision = 17L, flags = "", width = 0L)),
    check_spec(paste0("sprintf %", family), sprintf(spec_format(spec), x), x, spec),
    if (is.na(c_strtod(hex)) || !same_double(c_strtod(hex), x)) "sprintf %a: value",
    check_format(x),
    check_spec(paste0("formatC %", family),
      formatC(x, width = width_c, digits = digits, format = spec$conv, flag = spec$flags),
      x, spec_c, width_c),
    check_round_trip("deparse digits17", deparsed, x),
    check_round_trip("deparse hexNumeric", deparse(x, control = "hexNumeric"), x),
    if (!identical(dput_text, deparsed)) "dput digits17: differs from deparse"
  )
  if (length(failed)) {
    stop(errorCondition(
      paste(failed, input_class(x), sep = ": ", collapse = "\n"),
      class = "check_failure"
    ))
  }
}

fuzz(platform_wrap(test_one_input), engine = "none")
