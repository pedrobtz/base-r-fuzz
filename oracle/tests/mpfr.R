# The Stage 11 oracle: MPFR references for the special functions, the
# Bessel functions and the distributions. Expected values are exact
# (rationals with a power-of-two denominator, or closed forms), from
# DLMF or Abramowitz and Stegun, or identities the code does not use
# (Wronskians, MPFR's own incomplete gamma).
library(oracle)

check <- function(ok, what) if (!isTRUE(ok)) stop("oracle self-test failed: ", what)
ref <- function(o) o[[1L]]
close <- function(a, b, rel = 1e-15) abs(a - b) <= rel * abs(b)

check(grepl("^[4-9]\\.", mpfr_version()), "MPFR 4 or later")

# special functions
check(ref(mp_special("gamma", 5)) == 24, "gamma(5) = 24")
check(ref(mp_special("gamma", 0.5)) == 1.7724538509055161, "gamma(1/2) = sqrt(pi), 1.77245385090551602729...")
check(ref(mp_special("lgamma", 1)) == 0 && ref(mp_special("lgamma", 2)) == 0, "lgamma(1) = lgamma(2) = 0")
check(ref(mp_special("beta", 2, 3)) == 1 / 12, "beta(2, 3) = 1/12")
check(ref(mp_special("lbeta", 1e153, 8.7)) < 0 && is.finite(ref(mp_special("lbeta", 1e153, 8.7))), "lbeta with very unequal arguments does not cancel to 0")
check(ref(mp_special("log1p", 2^-60)) == 2^-60, "log1p(2^-60) = 2^-60")
check(ref(mp_special("expm1", -800)) == -1, "expm1(-800) = -1")
check(close(ref(mp_special("gamma", 1e-308)), 1e308), "gamma(1e-308) is about 1/x, finite")
# the mixed error: R's own gamma(5) is exact
check(mp_special("gamma", 5, 0, 24)[[4L]] == 0, "no error for an exact value")

# Bessel: values from Abramowitz and Stegun, table 9.1 (to 15 digits),
# and the Wronskians (DLMF 10.5.2 and 10.28.2), which the oracle does
# not use
check(close(ref(mp_bessel("J", 1, 0)), 0.765197686557967, 1e-14), "J0(1)")
check(close(ref(mp_bessel("Y", 1, 0)), 0.0882569642156770, 1e-14), "Y0(1)")
check(close(ref(mp_bessel("I", 1, 0)), 1.26606587775201, 1e-14), "I0(1)")
check(close(ref(mp_bessel("K", 1, 0)), 0.421024438240708, 1e-14), "K0(1)")
set.seed(11)
for (i in 1:40) {
  x <- runif(1, 0.1, 200)
  nu <- runif(1, 0, 20)
  j0 <- ref(mp_bessel("J", x, nu)); j1 <- ref(mp_bessel("J", x, nu + 1))
  y0 <- ref(mp_bessel("Y", x, nu)); y1 <- ref(mp_bessel("Y", x, nu + 1))
  w <- j1 * y0 - j0 * y1
  check(abs(w - 2 / (pi * x)) <= 1e-12 * (abs(j1 * y0) + abs(j0 * y1)), sprintf("J/Y Wronskian at x = %g, nu = %g", x, nu))
  i0 <- ref(mp_bessel("I", x, nu, TRUE)); i1 <- ref(mp_bessel("I", x, nu + 1, TRUE))
  k0 <- ref(mp_bessel("K", x, nu, TRUE)); k1 <- ref(mp_bessel("K", x, nu + 1, TRUE))
  check(abs(i0 * k1 + i1 * k0 - 1 / x) <= 1e-13 / x, sprintf("I/K Wronskian at x = %g, nu = %g", x, nu))
}

# distributions: exact tails
check(ref(mp_dist("binom", "p", 3, c(10, 0.25))) == 813564 / 1048576, "pbinom(3, 10, 1/4) = 813564 / 4^10")
check(ref(mp_dist("hyper", "p", 1, c(5, 5, 3))) == 0.5, "phyper(1, 5, 5, 3) = 1/2")
check(ref(mp_dist("t", "p", 1, 1)) == 0.75, "pt(1, 1) = 3/4")
check(ref(mp_dist("t", "p", 0, 5)) == 0.5, "pt(0, 5) = 1/2")
check(ref(mp_dist("beta", "p", 0.25, c(1, 1))) == 0.25, "pbeta(1/4, 1, 1) = 1/4")
check(ref(mp_dist("beta", "p", 0.5, c(2, 2))) == 0.5, "pbeta(1/2, 2, 2) = 1/2")
check(ref(mp_dist("f", "p", 1, c(2, 2))) == 0.5, "pf(1, 2, 2) = 1/2")
check(ref(mp_dist("geom", "p", 2, 0.5)) == 0.875, "pgeom(2, 1/2) = 7/8")
check(ref(mp_dist("unif", "p", 0.25, c(0, 1), FALSE)) == 0.75, "punif upper")
check(close(ref(mp_dist("norm", "p", -1, c(0, 1))), 0.158655253931457, 1e-14), "pnorm(-1)")
check(close(ref(mp_dist("norm", "p", -40, c(0, 1), TRUE, TRUE)), -804.608442013754, 1e-14), "pnorm(-40, log), against the asymptotic series (A&S 26.2.12)")
check(close(ref(mp_dist("gamma", "p", 1, c(1, 1))), 0.632120558828558, 1e-14), "pgamma(1, 1) = 1 - 1/e")
check(close(ref(mp_dist("pois", "d", 0, 2, TRUE, TRUE)), -2), "dpois(0, 2, log) = -2")
check(close(ref(mp_dist("weibull", "p", 1.2304585484428553e-84, c(3, 4.78075), TRUE, TRUE)), 3 * log(1.2304585484428553e-84 / 4.78075), 1e-14), "pweibull lower log for a tiny tail")
# the incomplete gamma against MPFR's own (mpfr_gamma_inc)
for (i in 1:60) {
  a <- runif(1, 0.1, 50)
  y <- runif(1, 0.01, 3) * a
  q <- ref(mp_dist("gamma", "p", y, c(a, 1), FALSE))
  g <- mp_gamma_inc(a, y)
  check(close(q, g, 1e-14), sprintf("pgamma upper at a = %g, x = %g against mpfr_gamma_inc", a, y))
}
# quantiles: R's qnorm(0.975) is within the backward measure, a double
# far off is not; discrete quantiles bracket p
check(mp_qcheck("norm", c(0, 1), TRUE, FALSE, 0.975, 1.959963984540054)[[1L]] == 0, "qnorm(0.975)")
check(mp_qcheck("norm", c(0, 1), TRUE, FALSE, 0.975, 1.96)[[1L]] > 1e6, "a wrong quantile is far")
o <- mp_qdiscrete("binom", c(10, 0.25), TRUE, FALSE, 813564 / 1048576, 3)
check(o[[1L]] < 0 && o[[2L]] == 0, "qbinom at an exact p: F(2) < p = F(3)")

cat("oracle MPFR self-test passed:", mpfr_version(), R.version.string, R.version$platform, "\n")
