# Target: gamma(), lgamma(), beta(), lbeta(), log1p() and expm1() on
# doubles: small, tiny and subnormal arguments, negative ones near the
# poles and below gamma()'s underflow at -170.6, large ones to 2^1023,
# the roots of lgamma at 1 and 2, and beta()'s two paths either side of
# a + b = 171.6 (src/nmath/gamma.c, lgamma.c, beta.c, lbeta.c; log1p
# and expm1 are the C library's, through arithmetic.c).
#
# Oracle: MPFR (oracle/src/mpfr.c, mpfr_gamma, mpfr_lngamma, mpfr_lgamma,
# mpfr_log1p, mpfr_expm1; lbeta as lgamma sums at a precision that
# covers their cancellation), with Ziv's loop for correct rounding. The
# error is the mixed forward-backward error (Higham 2002, section 1.5):
# R's value against f at inputs each within an ulp of the given ones,
# in ulps of the result. Tolerances (harnesses/lib/maths.R):
#   - log1p, expm1: 2 ulps, from glibc's documented maximum (1 or 2
#     ulps, by architecture); a platform beyond it is a C library
#     difference, recorded as a platform row;
#   - gamma, lgamma, beta, lbeta: 8, R's own code: the MPFR comparison
#     on macOS arm64 needed at most 4.2 over 6000 inputs each, outside
#     the findings.
#
# Documented, so not reported:
#   - ?gamma: gamma() and lgamma() warn ("full precision may not have
#     been achieved") within about 1e-8 of a negative integer below -10;
#     a value that fails with the warning is documented;
#   - a reference below DBL_MIN, where any result of at most that
#     magnitude is allowed (C11 7.12.1p6: an underflowing result is
#     implementation-defined);
#   - lgamma()'s sign: it is log|gamma(x)|.
#
# Input (harnesses/special_functions.gen.R): byte 1 the function, bytes
# 2-17 x and y, little-endian doubles.
#
# Each failing check gives one line, "<function>: <how>: <class>": how
# is "more than the tolerance", "infinite", "zero", "NaN" or "error",
# and the class is one edge of the input: "subnormal", "below -170.6",
# "below -10", "negative", "above 171" or "ordinary"; for beta and
# lbeta, "subnormal", "a + b below 171.6" or "a + b above 171.6".

library(zufuzz)

# Stage 9: platform_output() and platform_wrap() (harnesses/lib/platform.R);
# Stage 11: the checks (harnesses/lib/maths.R).
local({
  file_arg <- grep("^--file=", commandArgs(FALSE), value = TRUE)
  dir <- file.path(dirname(sub("^--file=", "", file_arg[1L])), "lib")
  if (!length(file_arg) || !file.exists(file.path(dir, "platform.R"))) dir <- file.path("harnesses", "lib")
  sys.source(file.path(dir, "platform.R"), envir = globalenv())
  sys.source(file.path(dir, "maths.R"), envir = globalenv())
})

test_one_input <- function(data) {
  if (length(data) < 17L) {
    return(invisible())
  }
  fn <- special_fns[[as.integer(data[[1L]]) %% length(special_fns) + 1L]]
  v <- maths_doubles(data, 2L, 2L)
  maths_report(special_checks(fn, v[[1L]], v[[2L]]))
}

fuzz(platform_wrap(test_one_input), engine = "none")
