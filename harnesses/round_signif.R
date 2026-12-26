# Target: round(x, digits) and signif(x, digits) on doubles, over
# decimal ties and their neighbours, powers of ten, halves, subnormals,
# values near DBL_MAX, and digits from -340 to 340, fractional, NA and
# infinite.
#
# The long double suspicion does not hold here: R's code for both
# (src/nmath/fround.c and fprec.c, R_pow_di() in arithmetic.c) has no
# long double. What can differ between platforms is the C library:
# signif() takes log10() and nearbyint(), round() logb(), floor(),
# ceil() and fmod().
#
# Oracles:
#   - the platforms, through the Stage 9 comparison: no check judges
#     most outputs, so every platform must give the same bits;
#   - round(x, d) with d < 0 rounds to a multiple of 10^-d (?Round:
#     "Rounding to a negative number of digits means rounding to a power
#     of ten, so for example round(x, digits = -2) rounds to the nearest
#     hundred"). For |x| < 2^52 and -22 <= d < 0 that multiple is a
#     double, so the result must be one: r / 10^-d an integer, and r its
#     product with 10^-d, exactly;
#   - signif(x, d) for d of 17 to 22 is x: 17 significant digits name
#     every double, so rounding x to 17 or more gives x back.
#
# Documented, so not checked or not reported:
#   - ?Round's "signif(x, dig) is the same as round(x, dig -
#     ceiling(log10(abs(x))))": the two use different code (fprec.c, and
#     fround.c's algorithm of R 4.0.0) and differ by an ulp or so near
#     decimal ties, which ?Round allows: "round(0.15, 1) could be either
#     0.1 or 0.2", and rounding "may be surprising". In a first local
#     run (macOS arm64) they differed on 12% of the inputs.
#   - which neighbour a decimal tie or a value close to one rounds to,
#     for the same reason, and for subnormals, whose spacing is coarser
#     than the decimals they are rounded to.
#   - NA against NaN (?NA), compared as equal.
#
# Input (harnesses/round_signif.gen.R): bytes 1-8 x, bytes 9-10 the
# digits d (signed 16-bit), byte 11 the mode: mode %% 4 is 0 for d as an
# integer, 1 for d + 0.5, 2 for d as a double, 3 for a special digits
# value, (mode %/% 4) %% 4 choosing NA_integer_, Inf, -Inf or NaN.
#
# Each failing check gives one line, "<function>: <how>: <class>": how
# is "digits < 0: not a multiple of 10^-digits" or "digits 17..22: not
# x", and the class is the magnitude of x: "subnormal", "below 1e-300",
# "above 1e300" or "ordinary". Never the value.
library(zufuzz)
# Stage 9: platform_output() and platform_wrap() (harnesses/lib/platform.R).
local({
  file_arg <- grep("^--file=", commandArgs(FALSE), value = TRUE)
  lib <- file.path(dirname(sub("^--file=", "", file_arg[1L])), "lib", "platform.R")
  if (!length(file_arg) || !file.exists(lib)) lib <- file.path("harnesses", "lib", "platform.R")
  sys.source(lib, envir = globalenv())
})

double_bits <- function(x) writeBin(as.double(x), raw(), size = 8L, endian = "big")
same_value <- function(a, b) {
  if (is.na(a) || is.na(b)) is.na(a) && is.na(b) else identical(double_bits(a), double_bits(b))
}

magnitude <- function(x) {
  a <- abs(x)
  if (a < .Machine$double.xmin) {
    "subnormal"
  } else if (a < 1e-300) {
    "below 1e-300"
  } else if (a > 1e300) {
    "above 1e300"
  } else {
    "ordinary"
  }
}

test_one_input <- function(data) {
  if (length(data) < 11L) {
    return(invisible())
  }
  x <- readBin(data[1:8], "double", size = 8L, endian = "little")
  d <- readBin(data[9:10], "integer", size = 2L, endian = "little", signed = TRUE)
  mode <- as.integer(data[[11L]])
  digits <- switch(mode %% 4L + 1L,
    d,
    d + 0.5,
    as.double(d),
    list(NA_integer_, Inf, -Inf, NaN)[[(mode %/% 4L) %% 4L + 1L]]
  )
  r <- round(x, digits)
  s <- signif(x, digits)
  cls <- if (is.finite(x) && x != 0) magnitude(x) else "zero or not finite"
  platform_output("round", r, check = "round", class = cls)
  platform_output("signif", s, check = "signif", class = cls)

  failed <- character()
  fail <- function(f, how) failed <<- c(failed, paste(f, how, cls, sep = ": "))
  if (is.finite(x) && x != 0 && !is.na(digits) && is.finite(digits)) {
    # round() takes floor(digits + 0.5), signif() round(digits).
    d_round <- floor(digits + 0.5)
    if (d_round < 0 && d_round >= -22 && abs(x) < 2^52) {
      p <- 1
      for (i in seq_len(-d_round)) p <- p * 10
      q <- r / p
      if (!is.finite(r) || q != round(q) || q * p != r) fail("round", "digits < 0: not a multiple of 10^-digits")
    }
    d_signif <- round(digits)
    if (d_signif >= 17 && d_signif <= 22 && !same_value(s, x)) fail("signif", "digits 17..22: not x")
  }
  if (length(failed)) {
    stop(errorCondition(paste(failed, collapse = "\n"), class = "check_failure"))
  }
}

fuzz(platform_wrap(test_one_input), engine = "none")
