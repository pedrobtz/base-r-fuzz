# Stage 11: references from MPFR (oracle/src/mpfr.c). Each returns
# c(reference, ulps, precision, mixed): the reference rounded to double,
# R's value r's error in ulps of the reference's binade, the working
# precision in bits, and the mixed forward-backward error (|ulps| unless
# it exceeds mixed_from: then the error relative to an ulp of the
# result plus how far f moves when each input moves by an ulp); all NA
# where the oracle cannot compute the value (outside the ranges its
# series and expansions cover).

# gamma, lgamma, beta, lbeta, log1p, expm1 or digamma of x (and y).
mp_special <- function(fn, x, y = 0, r = NA_real_, mixed_from = 1) {
  .Call(oracle_mp_special, as.character(fn), as.double(x), as.double(y), as.double(r), as.double(mixed_from))
}

# Bessel J, Y, I or K of order nu at x.
mp_bessel <- function(kind, x, nu, scaled = FALSE, r = NA_real_, mixed_from = 1) {
  .Call(oracle_mp_bessel, as.character(kind), as.double(x), as.double(nu), as.logical(scaled), as.double(r), as.double(mixed_from))
}

# The density ("d") or a tail ("p") of a distribution at x, with up to
# three parameters in R's order (nbinom_mu: size, mu; hyper: m, n, k).
# perturb: which of x and the parameters the mixed error may move, as
# a logical vector of length 4 (x first).
mp_dist <- function(dist, what, x, pars, lower = TRUE, log = FALSE, r = NA_real_,
                    mixed_from = Inf, perturb = c(TRUE, TRUE, TRUE, TRUE)) {
  mask <- sum(2L^(which(rep_len(as.logical(perturb), 4L)) - 1L))
  .Call(oracle_mp_dist, as.character(dist), as.character(what), as.double(x),
    as.double(pars), as.logical(lower), as.logical(log), as.double(r),
    as.double(mixed_from), as.integer(mask))
}

# A continuous quantile x for probability p: c(backward error, best
# double, NA). support: the interval outside which the tails are 0 and 1.
mp_qcheck <- function(dist, pars, lower, log, p, x, support = c(-Inf, Inf),
                      perturb = c(TRUE, TRUE, TRUE, TRUE)) {
  mask <- sum(2L^(which(rep_len(as.logical(perturb), 4L)) - 1L))
  .Call(oracle_mp_qcheck, as.character(dist), as.double(pars), as.logical(lower),
    as.logical(log), as.double(p), as.double(x), as.double(support[[1L]]), as.double(support[[2L]]),
    as.integer(mask))
}

# A discrete quantile k: c(F(k - 1) - p, F(k) - p), relative to p (or
# absolute on the log scale).
mp_qdiscrete <- function(dist, pars, lower, log, p, k) {
  .Call(oracle_mp_qdiscrete, as.character(dist), as.double(pars), as.logical(lower),
    as.logical(log), as.double(p), as.double(k))
}

mpfr_version <- function() .Call(oracle_mpfr_version)

# MPFR's own regularized upper incomplete gamma, for the self-test.
mp_gamma_inc <- function(a, y) .Call(oracle_mp_gamma_inc, as.double(a), as.double(y))
