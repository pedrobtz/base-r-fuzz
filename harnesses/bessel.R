# Target: besselJ(), besselY(), besselI() and besselK(), the last two
# also with expon.scaled = TRUE, for x from 2^-40 to 1e5 and orders
# from -10 to 200: integers, fractions, integers give or take 2^-50 to
# 2^-5, and negative orders, which R reflects (src/nmath/bessel_[ijky].c,
# Cody's Netlib SPECFUN codes).
#
# Oracle: MPFR (oracle/src/mpfr.c): mpfr_jn and mpfr_yn at integer
# orders; otherwise the power series of J and I, the Hankel asymptotic
# expansions past x = 40 (their terms down to 2^-200), K by its integral
# representation (A&S 9.6.11) and Y and K at other orders by the
# reflection formulas, each in Ziv's loop. The series and the
# expansions agree to half an ulp where both apply. The error is the
# mixed forward-backward error (Higham 2002, section 1.5) in ulps of the
# result, with tolerance 8: the MPFR comparison on macOS arm64 needed at
# most 3 for integer orders and 5.2 for besselJ() at negative orders,
# whose reflection bessel_j.c calls "probably suboptimal".
#
# Documented, so not reported:
#   - ?Bessel: "The current algorithms will give warnings about
#     accuracy loss for large arguments"; a value that fails with one of
#     R's precision or range warnings is documented;
#   - a reference below DBL_MIN, where any result of at most that
#     magnitude is allowed (C11 7.12.1p6).
# Orders beyond 1000 in magnitude are compared between platforms only.
#
# Input (harnesses/bessel.gen.R): byte 1 the function, bytes 2-17 x and
# nu, little-endian doubles.
#
# Each failing check gives one line, "bessel<kind>: <how>: <class>":
# kind is J, Y, I, "I scaled", K or "K scaled", how is "more than the
# tolerance", "infinite", "zero", "NaN" or "error", and the class is the
# first of "negative order", "order above 100", "x above 705" (where
# unscaled besselK() and besselI() stop), "x above 30" and "ordinary".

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
  kind <- bessel_kinds[[as.integer(data[[1L]]) %% length(bessel_kinds) + 1L]]
  v <- maths_doubles(data, 2L, 2L)
  maths_report(bessel_checks(kind, v[[1L]], v[[2L]]))
}

fuzz(platform_wrap(test_one_input), engine = "none")
