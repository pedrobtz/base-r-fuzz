# Target: the d, p and q functions of 18 distributions (norm, lnorm,
# gamma, chisq, beta, t, f, exp, weibull, logis, cauchy, unif, binom,
# pois, nbinom with prob and with mu, geom, hyper), in both tails and
# both scales, at ordinary, small and large parameters and out to the
# far tails (src/nmath/[dpq]*.c, toms708.c, qDiscrete_search.h).
#
# Oracle: MPFR (oracle/src/mpfr.c), in Ziv's loop: log densities from
# lgamma and log1p sums; tails from the regularized incomplete gamma
# (series and Legendre's continued fraction) and beta (Lentz's
# continued fraction), the t tail as I_w(n/2, 1/2)/2, erfc's log with
# its asymptotic series, and direct sums for hyper. Checks
# (harnesses/lib/maths.R, dist_checks()):
#   - d and p (4 tails and scales): the mixed forward-backward error
#     (Higham 2002, section 1.5), moving x and the continuous
#     parameters by an ulp; on the log scale with |log p| < 1, the
#     error of p itself (|R - log p| / DBL_EPSILON) when smaller: the
#     log scale is for range, and near log p = 0 the other tail carries
#     the relative accuracy;
#   - q at the correctly rounded p: for continuous distributions the
#     backward error (0 when p lies between F at the doubles next to
#     R's x, else |F(x) - p| over p's ulp, the move of F across those
#     doubles and the parameters' share); for discrete ones F(k - 1) <
#     p' <= F(k) (upper tails F(k) < p' <= F(k - 1)), p' being p with
#     R's own fuzz (qDiscrete_search.h), give or take p's tolerance and
#     the parameters' share;
#   - q(p(x)) with R's own p, judged the same way.
# Tolerances (dist_tolerance(), with where each comes from): 16 for d
# and p (64 for those on TOMS 708, "about 14 significant digits"),
# plus 4 |log value| off the log scale (nmath takes exp() of a log,
# R_D_exp); 16 for qnorm ("up to about 16 digits") and the closed-form
# quantiles, 64 for qgamma (EPS_N), 1024 for qbeta and qf (AS 109's
# acu), 4096 for qt (its Cauchy branch for |df - 1| < 1e-12); 0, with
# the fuzz, for discrete quantiles.
#
# Documented, so not reported:
#   - ?pbeta: on the log scale TOMS 708 "underflow to -Inf ... still
#     happens ... Underflow to -Inf now typically signals a warning", and
#     qbeta() warns "is not accurate": a value that fails with such a
#     warning is documented;
#   - a density or probability below DBL_MIN, where any result of at
#     most that magnitude is allowed (C11 7.12.1p6);
#   - parameters outside the oracle's ranges (non-finite, boundary,
#     non-integer counts, hyper's m + n above 1e6): compared between
#     platforms only.
# A call that runs past 10 seconds is stopped at R's next interrupt
# check and reported "slow".
#
# Input (harnesses/distributions.gen.R): byte 1 the distribution,
# bytes 2-33 x and three parameters, little-endian doubles.
#
# Each failing check gives one line, "<output>: <how>: <class>": the
# output is the function, tail and scale ("pgamma upper log", "qgamma
# lower", "qgamma(pgamma) lower"); how is "more than the tolerance",
# "more than the tolerance from the quantile", "below the quantile",
# "above the quantile", "infinite", "zero", "NaN", "slow" or "error";
# the class is the first of "parameter above 1e5", "parameter below
# 1e-3", "far tail" (log p below -690), "tail" (below -35) and
# "ordinary".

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
  if (length(data) < 33L) {
    return(invisible())
  }
  dist <- dist_names[[as.integer(data[[1L]]) %% length(dist_names) + 1L]]
  v <- maths_doubles(data, 2L, 4L)
  maths_report(dist_checks(dist, v[[1L]], v[2:4], dist_tolerance))
}

fuzz(platform_wrap(test_one_input), engine = "none")
