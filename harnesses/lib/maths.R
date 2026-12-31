# Stage 11: shared by the special_functions, bessel and distributions
# harnesses. The references come from MPFR (oracle/src/mpfr.c); this
# file says what each check compares and how its error is measured.
#
# Errors are in ulps of the reference's binade (oracle::mp_*()):
#   - "ulps": |R - f(x)| / ulp(f(x)), for exact inputs;
#   - "mixed": |R - f(x)| / (ulp(f(x)) + the mean move of f when each
#     input moves by an ulp, summed over the inputs), the mixed
#     forward-backward error of Higham, Accuracy and Stability of
#     Numerical Algorithms (2002), section 1.5: 1 or less when R's value
#     is within an ulp of f at inputs each within an ulp of the given
#     ones;
#   - for continuous quantiles, the backward error: 0 when p lies
#     between F at the doubles next to R's x, else |F(x) - p| / (ulp(p)
#     + half the move of F across those doubles), about the number of
#     ulps x is off by (oracle::mp_qcheck());
#   - for discrete quantiles, whether F(k - 1) < p <= F(k) with R's
#     own fuzz (src/nmath/qDiscrete_search.h: p * (1 - 8 DBL_EPSILON),
#     or 2 DBL_EPSILON on the log scale) and the p tolerance.

maths_eps <- .Machine$double.eps

# Calls expr, collecting warnings; an error becomes a "failed" string.
# A call that takes more than maths_seconds stops at R's next interrupt
# check (setTimeLimit()) and is "slow": nmath's searches check for
# interrupts, and some run for hours (qnbinom's linear search).
maths_seconds <- 10
maths_call <- function(expr) {
  warnings <- character()
  setTimeLimit(elapsed = maths_seconds, transient = TRUE)
  on.exit(setTimeLimit())
  value <- withCallingHandlers(
    tryCatch(expr, error = function(e) {
      m <- conditionMessage(e)
      structure(m, class = c(if (grepl("time limit", m)) "slow", "failed"))
    }),
    warning = function(w) {
      warnings <<- c(warnings, conditionMessage(w))
      invokeRestart("muffleWarning")
    }
  )
  list(value = value, warnings = warnings, failed = inherits(value, "failed"), slow = inherits(value, "slow"))
}

maths_doubles <- function(data, from, n) {
  bytes <- data[seq.int(from, length.out = 8L * n)]
  readBin(bytes, "double", n, size = 8L, endian = "little")
}

# The ulp of x's binade, 2^-1074 below DBL_MIN.
maths_ulp <- function(x) {
  a <- abs(x)
  if (!is.finite(a)) {
    return(NA_real_)
  }
  if (a < .Machine$double.xmin) {
    return(2^-1074)
  }
  e <- floor(log2(a))
  # log2() may round up just below a power of two
  if (2^e > a) e <- e - 1
  if (2^(e + 1) <= a) e <- e + 1
  2^(e - 52)
}

# How a value is wrong, for the fingerprint.
maths_how <- function(value, ref) {
  if (is.na(value)) {
    "NaN"
  } else if (is.infinite(value) && is.finite(ref)) {
    "infinite"
  } else if (value == 0 && ref != 0) {
    "zero"
  } else {
    "more than the tolerance"
  }
}

# One output judged against MPFR: err is the mixed error from o (an
# oracle::mp_*() result) and the tolerance t. A reference below DBL_MIN
# in magnitude accepts any value no larger than DBL_MIN: C11 7.12.1p6
# lets an underflowing result be any value of at most that magnitude.
maths_result <- function(out, r, o, t, class, accepted = accuracy_warning) {
  ref <- o[1]
  err <- o[4]
  how <- NULL
  documented <- FALSE
  if (r$failed) {
    how <- if (r$slow) "slow" else "error"
  } else if (!is.na(ref)) {
    tiny <- is.finite(ref) && abs(ref) < .Machine$double.xmin && !is.na(r$value) && abs(r$value) <= .Machine$double.xmin
    if (tiny) {
      err <- 0
    } else if (is.na(err) || err > t) {
      how <- maths_how(r$value, ref)
    }
  }
  if (!is.null(how) && length(r$warnings) && accepted(r$warnings)) {
    how <- NULL
    documented <- TRUE
  } else if (is.null(how) && !is.na(ref) && !identical(r$value, ref)) {
    documented <- TRUE
  }
  list(out = out, value = r$value, reference = ref, err = err, tol = t, how = how, class = class,
    warnings = r$warnings, documented = documented)
}

# --- Special functions -----------------------------------------------------

# Tolerances (header of harnesses/special_functions.R):
#   - log1p, expm1: 2 ulps. R calls the C library's (Rlog1p and Rexpm1
#     in arithmetic.c); glibc's manual lists at most 1 or 2 ulps for
#     them, depending on the architecture.
#   - gamma, lgamma, beta, lbeta: 8 in the mixed measure. R's own code
#     (gamma.c, lgamma.c, beta.c, lbeta.c: Chebyshev series and the
#     Stirling correction lgammacor()); the MPFR comparison on macOS
#     arm64 needed at most 4.2 over 6000 inputs each, outside the
#     findings.
special_fns <- c("gamma", "lgamma", "beta", "lbeta", "log1p", "expm1")
special_tolerance <- function(fn) if (fn %in% c("log1p", "expm1")) 2 else 8

# The input's class: one edge only.
special_class <- function(fn, x, y) {
  if (!is.finite(x) || (fn %in% c("beta", "lbeta") && !is.finite(y))) {
    return("not finite")
  }
  if (fn %in% c("beta", "lbeta")) {
    v <- c(x, y)
    if (any(abs(v) < .Machine$double.xmin & v != 0)) {
      return("subnormal")
    }
    if (is.finite(x + y) && x + y < 171.61447887182298) {
      return("a + b below 171.6")
    }
    return("a + b above 171.6")
  }
  a <- abs(x)
  if (a != 0 && a < .Machine$double.xmin) {
    "subnormal"
  } else if (x < -170.5674972726612) {
    "below -170.6"
  } else if (x < -10) {
    "below -10"
  } else if (x < 0) {
    "negative"
  } else if (x > 171) {
    "above 171"
  } else {
    "ordinary"
  }
}

special_call <- function(fn, x, y) {
  switch(fn,
    gamma = gamma(x),
    lgamma = lgamma(x),
    beta = beta(x, y),
    lbeta = lbeta(x, y),
    log1p = log1p(x),
    expm1 = expm1(x)
  )
}

special_checks <- function(fn, x, y) {
  r <- maths_call(special_call(fn, x, y))
  t <- special_tolerance(fn)
  o <- c(NA_real_, NA_real_, NA_real_, NA_real_)
  # ?gamma: "not defined for zero and negative integers (when NaN is
  # returned)"
  pole <- fn == "gamma" && is.finite(x) && x <= 0 && x == round(x)
  if (!r$failed && is.finite(x) && !pole && (!fn %in% c("beta", "lbeta") || (is.finite(y) && x > 0 && y > 0))) {
    v <- if (is.numeric(r$value) && length(r$value) == 1L) r$value else NA_real_
    o <- oracle::mp_special(fn, x, y, v, mixed_from = t)
    # gamma() past |x| = 10 and beta() past a + b = 171.6 are exp() of
    # a log (gamma.c, beta.c): an ulp of error in a log L is |L| ulps
    # of the value
    if (!is.na(o[1]) && is.finite(o[1]) && o[1] != 0 && ((fn == "gamma" && abs(x) > 10) || (fn == "beta" && x + y >= 171.61447887182298))) {
      t <- t + 4 * abs(log(abs(o[1])))
    }
  }
  list(maths_result(fn, r, o, t, special_class(fn, x, y)))
}

# --- Bessel functions --------------------------------------------------------

# Tolerance: 8 in the mixed measure. bessel_[ijky].c are Cody's
# (Netlib SPECFUN) recurrences, accurate to a few ulps where they do
# not warn (the MPFR comparison: at most 3 for integer orders and 5.2
# for J at negative orders, by reflection, which bessel_j.c calls
# "probably suboptimal"). ?Bessel: "The current algorithms will give
# warnings about accuracy loss for large arguments"; a value that fails
# with such a warning is documented.
bessel_kinds <- c("J", "Y", "I", "I scaled", "K", "K scaled")
bessel_tolerance <- 8
bessel_warning <- function(w) any(grepl("precision|out of range|ncalc", w))

bessel_class <- function(x, nu) {
  if (nu < 0) {
    "negative order"
  } else if (nu > 100) {
    "order above 100"
  } else if (x > 705.342) {
    "x above 705"
  } else if (x > 30) {
    "x above 30"
  } else {
    "ordinary"
  }
}

bessel_checks <- function(kind, x, nu) {
  scaled <- grepl("scaled", kind, fixed = TRUE)
  k <- substr(kind, 1L, 1L)
  r <- maths_call(switch(k,
    J = besselJ(x, nu),
    Y = besselY(x, nu),
    I = besselI(x, nu, scaled),
    K = besselK(x, nu, scaled)
  ))
  o <- c(NA_real_, NA_real_, NA_real_, NA_real_)
  if (!r$failed && is.finite(x) && x > 0 && is.finite(nu) && abs(nu) <= 1000) {
    v <- if (is.numeric(r$value) && length(r$value) == 1L) r$value else NA_real_
    o <- oracle::mp_bessel(k, x, nu, scaled, v, mixed_from = bessel_tolerance)
  }
  cls <- if (is.finite(x) && is.finite(nu)) bessel_class(x, nu) else "not finite"
  list(maths_result(paste0("bessel", kind), r, o, bessel_tolerance, cls, bessel_warning))
}

# --- Distributions ------------------------------------------------------

# Which of x and the parameters the mixed error may move: the
# continuous ones (a discrete x, binom's size and hyper's counts stay).
dist_perturb <- function(dist) {
  switch(dist,
    binom = c(FALSE, FALSE, TRUE, FALSE),
    pois = , geom = c(FALSE, TRUE, FALSE, FALSE),
    nbinom = , nbinom_mu = c(FALSE, TRUE, TRUE, FALSE),
    hyper = c(FALSE, FALSE, FALSE, FALSE),
    c(TRUE, TRUE, TRUE, TRUE)
  )
}

# The error of one d or p value, in the measure the header gives:
# mixed, and for |log p| < 1 the error of p itself, |R - log p| / eps,
# when that is smaller (R's log scale is for range; near log p = 0 the
# other tail carries the relative accuracy).
dist_error <- function(dist, what, x, pars, lower, log, value, t) {
  o <- oracle::mp_dist(dist, what, x, pars, lower, log, value,
    mixed_from = t, perturb = dist_perturb(dist))
  err <- o[4]
  if (log && is.finite(o[1]) && abs(o[1]) < 1 && is.finite(value)) {
    err <- min(err, abs(value - o[1]) / maths_eps)
  }
  # an underflowing result may be any value up to DBL_MIN (C11 7.12.1p6)
  if (!log && is.finite(o[1]) && o[1] < .Machine$double.xmin && !is.na(value) && abs(value) <= .Machine$double.xmin) {
    err <- 0
  }
  c(ref = o[1], err = err)
}

# The tolerance of a d or p value that is not on the log scale: nmath
# computes them as exp() of a log (R_D_exp in dpq.h), so an error of a
# few ulps in a log L becomes |L| times that in the value. dhyper (and
# phyper, a sum times dhyper) is p1 p2 / p3 for three binomial
# densities, each exp() of its own log, so L is the sum of their sizes.
dist_tol <- function(t, ref, log, dist, x, pars) {
  if (log || !is.finite(ref) || ref <= 0) {
    return(t)
  }
  L <- abs(base::log(ref))
  if (dist == "hyper") {
    r <- pars[1]
    b <- pars[2]
    n <- pars[3]
    pr <- n / (r + b)
    L <- max(L, abs(stats::dbinom(x, r, pr, log = TRUE)) + abs(stats::dbinom(n - x, b, pr, log = TRUE)) +
      abs(stats::dbinom(n, r + b, pr, log = TRUE)))
  }
  t + 4 * L
}

# Each distribution: R's d, p and q with the parameters in R's order,
# how many parameters, the support (outside it the tails are 0 and 1)
# as a function of the parameters, whether it is discrete, and when the
# parameters are regular (the oracle covers only those; the rest are
# R's definitions at the boundaries, compared between platforms only).
pos <- function(v) is.finite(v) && v > 0
prob <- function(v) is.finite(v) && v > 0 && v < 1
whole <- function(v) is.finite(v) && v >= 0 && v == round(v) && v < 2^31
dist_specs <- list(
  norm = list(
    n = 2L, d = function(x, p, log) stats::dnorm(x, p[1], p[2], log = log),
    p = function(x, p, l, g) stats::pnorm(x, p[1], p[2], l, g), q = function(x, p, l, g) stats::qnorm(x, p[1], p[2], l, g),
    support = function(p) c(-Inf, Inf), regular = function(p) is.finite(p[1]) && pos(p[2])
  ),
  lnorm = list(
    n = 2L, d = function(x, p, log) stats::dlnorm(x, p[1], p[2], log = log),
    p = function(x, p, l, g) stats::plnorm(x, p[1], p[2], l, g), q = function(x, p, l, g) stats::qlnorm(x, p[1], p[2], l, g),
    support = function(p) c(0, Inf), regular = function(p) is.finite(p[1]) && pos(p[2])
  ),
  gamma = list(
    n = 2L, d = function(x, p, log) stats::dgamma(x, p[1], scale = p[2], log = log),
    p = function(x, p, l, g) stats::pgamma(x, p[1], scale = p[2], lower.tail = l, log.p = g),
    q = function(x, p, l, g) stats::qgamma(x, p[1], scale = p[2], lower.tail = l, log.p = g),
    support = function(p) c(0, Inf), regular = function(p) pos(p[1]) && pos(p[2])
  ),
  chisq = list(
    n = 1L, d = function(x, p, log) stats::dchisq(x, p[1], log = log),
    p = function(x, p, l, g) stats::pchisq(x, p[1], lower.tail = l, log.p = g),
    q = function(x, p, l, g) stats::qchisq(x, p[1], lower.tail = l, log.p = g),
    support = function(p) c(0, Inf), regular = function(p) pos(p[1])
  ),
  beta = list(
    n = 2L, d = function(x, p, log) stats::dbeta(x, p[1], p[2], log = log),
    p = function(x, p, l, g) stats::pbeta(x, p[1], p[2], lower.tail = l, log.p = g),
    q = function(x, p, l, g) stats::qbeta(x, p[1], p[2], lower.tail = l, log.p = g),
    support = function(p) c(0, 1), regular = function(p) pos(p[1]) && pos(p[2])
  ),
  t = list(
    n = 1L, d = function(x, p, log) stats::dt(x, p[1], log = log),
    p = function(x, p, l, g) stats::pt(x, p[1], lower.tail = l, log.p = g),
    q = function(x, p, l, g) stats::qt(x, p[1], lower.tail = l, log.p = g),
    support = function(p) c(-Inf, Inf), regular = function(p) pos(p[1])
  ),
  f = list(
    n = 2L, d = function(x, p, log) stats::df(x, p[1], p[2], log = log),
    p = function(x, p, l, g) stats::pf(x, p[1], p[2], lower.tail = l, log.p = g),
    q = function(x, p, l, g) stats::qf(x, p[1], p[2], lower.tail = l, log.p = g),
    support = function(p) c(0, Inf), regular = function(p) pos(p[1]) && pos(p[2])
  ),
  exp = list(
    n = 1L, d = function(x, p, log) stats::dexp(x, p[1], log = log),
    p = function(x, p, l, g) stats::pexp(x, p[1], l, g), q = function(x, p, l, g) stats::qexp(x, p[1], l, g),
    support = function(p) c(0, Inf), regular = function(p) pos(p[1])
  ),
  weibull = list(
    n = 2L, d = function(x, p, log) stats::dweibull(x, p[1], p[2], log = log),
    p = function(x, p, l, g) stats::pweibull(x, p[1], p[2], l, g), q = function(x, p, l, g) stats::qweibull(x, p[1], p[2], l, g),
    support = function(p) c(0, Inf), regular = function(p) pos(p[1]) && pos(p[2])
  ),
  logis = list(
    n = 2L, d = function(x, p, log) stats::dlogis(x, p[1], p[2], log = log),
    p = function(x, p, l, g) stats::plogis(x, p[1], p[2], l, g), q = function(x, p, l, g) stats::qlogis(x, p[1], p[2], l, g),
    support = function(p) c(-Inf, Inf), regular = function(p) is.finite(p[1]) && pos(p[2])
  ),
  cauchy = list(
    n = 2L, d = function(x, p, log) stats::dcauchy(x, p[1], p[2], log = log),
    p = function(x, p, l, g) stats::pcauchy(x, p[1], p[2], l, g), q = function(x, p, l, g) stats::qcauchy(x, p[1], p[2], l, g),
    support = function(p) c(-Inf, Inf), regular = function(p) is.finite(p[1]) && pos(p[2])
  ),
  unif = list(
    n = 2L, d = function(x, p, log) stats::dunif(x, p[1], p[2], log = log),
    p = function(x, p, l, g) stats::punif(x, p[1], p[2], l, g), q = function(x, p, l, g) stats::qunif(x, p[1], p[2], l, g),
    support = function(p) c(p[1], p[2]), regular = function(p) is.finite(p[1]) && is.finite(p[2]) && p[1] < p[2] && is.finite(p[2] - p[1])
  ),
  binom = list(
    n = 2L, discrete = TRUE, d = function(x, p, log) stats::dbinom(x, p[1], p[2], log = log),
    p = function(x, p, l, g) stats::pbinom(x, p[1], p[2], l, g), q = function(x, p, l, g) stats::qbinom(x, p[1], p[2], l, g),
    support = function(p) c(0, p[1]), regular = function(p) whole(p[1]) && p[1] > 0 && prob(p[2])
  ),
  pois = list(
    n = 1L, discrete = TRUE, d = function(x, p, log) stats::dpois(x, p[1], log = log),
    p = function(x, p, l, g) stats::ppois(x, p[1], l, g), q = function(x, p, l, g) stats::qpois(x, p[1], l, g),
    support = function(p) c(0, Inf), regular = function(p) pos(p[1])
  ),
  nbinom = list(
    n = 2L, discrete = TRUE, d = function(x, p, log) stats::dnbinom(x, p[1], p[2], log = log),
    p = function(x, p, l, g) stats::pnbinom(x, p[1], p[2], lower.tail = l, log.p = g),
    q = function(x, p, l, g) stats::qnbinom(x, p[1], p[2], lower.tail = l, log.p = g),
    support = function(p) c(0, Inf), regular = function(p) pos(p[1]) && prob(p[2])
  ),
  nbinom_mu = list(
    n = 2L, discrete = TRUE, d = function(x, p, log) stats::dnbinom(x, p[1], mu = p[2], log = log),
    p = function(x, p, l, g) stats::pnbinom(x, p[1], mu = p[2], lower.tail = l, log.p = g),
    q = function(x, p, l, g) stats::qnbinom(x, p[1], mu = p[2], lower.tail = l, log.p = g),
    support = function(p) c(0, Inf), regular = function(p) pos(p[1]) && pos(p[2])
  ),
  geom = list(
    n = 1L, discrete = TRUE, d = function(x, p, log) stats::dgeom(x, p[1], log = log),
    p = function(x, p, l, g) stats::pgeom(x, p[1], l, g), q = function(x, p, l, g) stats::qgeom(x, p[1], l, g),
    support = function(p) c(0, Inf), regular = function(p) prob(p[1])
  ),
  hyper = list(
    n = 3L, discrete = TRUE, d = function(x, p, log) stats::dhyper(x, p[1], p[2], p[3], log = log),
    p = function(x, p, l, g) stats::phyper(x, p[1], p[2], p[3], l, g), q = function(x, p, l, g) stats::qhyper(x, p[1], p[2], p[3], l, g),
    support = function(p) c(max(0, p[3] - p[2]), min(p[3], p[1])),
    regular = function(p) whole(p[1]) && whole(p[2]) && whole(p[3]) && p[3] <= p[1] + p[2] && p[1] + p[2] <= 1e6
  )
)
dist_names <- names(dist_specs)
variants <- list(
  list(name = "lower", lower = TRUE, log = FALSE),
  list(name = "upper", lower = FALSE, log = FALSE),
  list(name = "lower log", lower = TRUE, log = TRUE),
  list(name = "upper log", lower = FALSE, log = TRUE)
)

# The input's class, for the fingerprint: one edge only (Stage 8's
# lesson: classes that combine edges split one bug into dozens).
dist_class <- function(spec, pars, prob_ref = NULL, log = FALSE) {
  cont <- pars[seq_len(spec$n)]
  if (isTRUE(spec$discrete)) cont <- cont[!vapply(cont, whole, NA)]
  if (any(abs(cont[is.finite(cont)]) > 1e5)) {
    return("parameter above 1e5")
  }
  if (any(abs(cont[is.finite(cont) & cont != 0]) < 1e-3)) {
    return("parameter below 1e-3")
  }
  if (!is.null(prob_ref) && is.finite(prob_ref)) {
    lp <- if (log) prob_ref else log(prob_ref)
    if (lp < -690) {
      return("far tail")
    }
    if (lp < -35) {
      return("tail")
    }
  }
  "ordinary"
}

# R's own fuzz in its discrete quantiles (qDiscrete_search.h):
# p * (1 -+ 8 DBL_EPSILON), and p * (1 +- 2 DBL_EPSILON) for log p.
discrete_fuzz <- function(log) if (log) 2 * maths_eps else 8 * maths_eps

# The largest move of F(k - 1) or F(k) when a continuous parameter
# moves by an ulp either way, summed over the parameters, in o's units
# (relative to p, or absolute on the log scale).
q_param_share <- function(dist, pars, v, p, k) {
  move <- dist_perturb(dist)[-1][seq_along(pars)]
  total <- 0
  for (j in c(k - 1, k)) {
    if (j < 0) next
    f0 <- oracle::mp_dist(dist, "p", j, pars, v$lower, v$log)[1]
    if (!is.finite(f0)) next
    m <- 0
    for (i in which(move)) {
      for (dir in c(-Inf, Inf)) {
        q <- pars
        q[i] <- maths_next(q[i], dir)
        f1 <- oracle::mp_dist(dist, "p", j, q, v$lower, v$log)[1]
        if (is.finite(f1)) m <- m + abs(f1 - f0) / 2
      }
    }
    total <- max(total, m)
  }
  if (v$log) total else total / abs(p)
}

# The double next to x towards dir.
maths_next <- function(x, dir) {
  if (!is.finite(x) || x == 0) {
    return(x)
  }
  u <- maths_ulp(x)
  # below a power of two the ulp halves going down
  down <- if (abs(x) == 2^floor(log2(abs(x))) && abs(x) > .Machine$double.xmin) u / 2 else u
  if (dir > 0) {
    if (x > 0) x + u else x + down
  } else {
    if (x > 0) x - down else x - u
  }
}

# Judges R's quantile r (a maths_call() result) of p: for continuous
# distributions the backward measure (oracle::mp_qcheck()) against tq;
# for discrete ones whether F(k - 1) < p' <= F(k) (lower tails; upper
# tails F(k) < p' <= F(k - 1)) for p' = p with R's fuzz, give or take
# the p tolerance tp. Returns err, how (NULL when right) and best (the
# double nearest the quantile, or k when right).
q_judge <- function(dist, pars, v, p, r, sup, tq, tp) {
  if (r$failed) {
    return(list(err = NA_real_, how = if (r$slow) "slow" else "error", best = NA_real_))
  }
  if (is.na(r$value)) {
    return(list(err = NA_real_, how = "NaN", best = NA_real_))
  }
  if (!isTRUE(dist_specs[[dist]]$discrete)) {
    o <- oracle::mp_qcheck(dist, pars, v$lower, v$log, p, r$value, sup, dist_perturb(dist))
    how <- if (!is.na(o[1]) && o[1] > tq) "more than the tolerance from the quantile"
    return(list(err = o[1], how = how, best = o[2]))
  }
  o <- oracle::mp_qdiscrete(dist, pars, v$lower, v$log, p, r$value)
  if (anyNA(o)) {
    return(list(err = NA_real_, how = NULL, best = NA_real_))
  }
  fz <- discrete_fuzz(v$log)
  delta <- tp * maths_eps
  if (v$log) {
    # o holds F - p; p' = p (1 + fz) lower, p (1 - fz) upper; near
    # log p = 0, p's own relative error, as for d and p
    shift <- if (v$lower) -fz * abs(p) else fz * abs(p)
    slack <- delta * max(abs(p), 1) + maths_ulp(p)
  } else {
    # o holds (F - p) / p; p' = p (1 - fz) lower, p (1 + fz) upper
    shift <- if (v$lower) -fz else fz
    slack <- delta + maths_eps
  }
  inside <- function(slack) {
    if (v$lower) o[2] >= shift - slack && o[1] < shift + slack else o[2] < shift + slack && o[1] >= shift - slack
  }
  ok <- inside(slack)
  if (!ok) {
    # the parameters' share of the mixed error: R's own F at k - 1
    # and k may be off by the move of F when a parameter moves an ulp
    slack <- slack + q_param_share(dist, pars, v, p, r$value)
    ok <- inside(slack)
  }
  if (ok) {
    return(list(err = 0, how = NULL, best = r$value))
  }
  below <- (v$lower && o[2] < shift - slack) || (!v$lower && o[2] >= shift + slack)
  list(err = 1, how = if (below) "below the quantile" else "above the quantile", best = NA_real_)
}

# Tolerances, in each check's measure (see the header), and where they
# come from:
#   - d, and p other than below: 16. nmath aims at full relative
#     accuracy (Loader's saddle point for dbinom, dpois and the
#     densities built on them; pgamma.c; Wichura's pnorm); 16 is what
#     the MPFR comparison on macOS arm64 needed in the mixed measure,
#     with headroom (largest seen: 4.5).
#   - p from TOMS 708 (pbeta and pt, pf, pbinom, pnbinom on it): 64.
#     Didonato and Morris (1992) give about 14 significant digits:
#     1e-14 / DBL_EPSILON is 45 ulps.
#   - qnorm and the closed forms (qlnorm, qexp, qweibull, qlogis,
#     qcauchy, qunif): 16; ?qnorm: "precise results up to about 16
#     digits".
#   - qgamma, qchisq: 64; qgamma.c stops Newton's method at a relative
#     step of EPS_N = 1e-15, about 5 ulps, and the starting value comes
#     from AS 91.
#   - qbeta, qf: 1024; qbeta.c's accuracy target acu is 1e-13 at best
#     (AS 109's 10^(-13 - 2.5/p^2 - 0.5/a^2), floored at 1e-300).
#   - qt: 4096; qt.c's accu is 1e-13 and it treats |df - 1| < 1e-12 as
#     the Cauchy distribution, about 2000 ulps off at df = 1 + 4.5e-13.
#   - discrete q: exact, with R's own fuzz and the p tolerance.
# Round trips use q's tolerance.
dist_tolerance <- function(fn, dist, variant) {
  toms708 <- c("beta", "t", "f", "binom", "nbinom", "nbinom_mu")
  if (fn == "d") {
    return(16)
  }
  if (fn == "p") {
    return(if (dist %in% toms708) 64 else 16)
  }
  if (isTRUE(dist_specs[[dist]]$discrete)) {
    return(0)
  }
  switch(dist,
    gamma = , chisq = 64,
    beta = , f = 1024,
    t = 4096,
    16
  )
}

# R's own warnings that a value is inaccurate: TOMS 708's underflow on
# the log scale (?pbeta: "Underflow to -Inf now typically signals a
# warning") and qbeta's "is not accurate". A value that fails with one
# of them is documented, not a finding.
accuracy_warning <- function(w) any(grepl("not accurate|precision|underflow|bratio|bgrat|bpser|bup|bcorr", w))

# Every check of one input. Returns a list of results, each a list:
# out (the output's name), value, reference, err (in the check's
# measure), tol, class, and how (NULL when the check passed or did not
# apply; else the reason, for the fingerprint). tol(fn, dist, variant)
# gives the tolerance; NULL there means the output is compared between
# platforms only.
dist_checks <- function(dist, x, pars, tol) {
  spec <- dist_specs[[dist]]
  pars <- pars[seq_len(spec$n)]
  discrete <- isTRUE(spec$discrete)
  regular <- isTRUE(spec$regular(pars)) && is.finite(x)
  sup <- if (regular) spec$support(pars) else c(-Inf, Inf)
  inside <- regular && x > sup[1] && x < sup[2]
  if (discrete) inside <- regular && x >= sup[1] && x <= sup[2] && x == round(x)
  out <- list()
  add <- function(...) out[[length(out) + 1L]] <<- list(...)
  short <- substr(dist, 1L, if (dist == "nbinom_mu") 6L else nchar(dist))
  fname <- function(f) paste0(f, short, if (dist == "nbinom_mu") " mu" else "")

  # d: log and not
  for (lg in c(FALSE, TRUE)) {
    name <- paste(fname("d"), if (lg) "log" else "")
    name <- trimws(name)
    r <- maths_call(spec$d(x, pars, lg))
    t <- tol("d", dist, if (lg) "log" else "")
    ref <- NA_real_
    err <- NA_real_
    how <- NULL
    if (inside && !r$failed && !is.null(t)) {
      o <- dist_error(dist, "d", x, pars, TRUE, lg, r$value, t)
      ref <- o[[1]]
      err <- o[[2]]
      t <- dist_tol(t, ref, lg, dist, x, pars)
      if (!is.na(ref) && (is.na(err) || err > t)) how <- maths_how(r$value, ref)
    }
    if (r$failed) how <- if (r$slow) "slow" else "error"
    add(out = name, fp = fname("d"), value = r$value, reference = ref, err = err, tol = t, how = how,
      class = dist_class(spec, pars, if (is.finite(ref)) ref, lg), warnings = r$warnings)
  }

  # p, q and q(p(x)) in each tail and scale; after one quantile runs
  # past the time limit, the input's other quantiles are skipped
  slow <- FALSE
  for (v in variants) {
    pname <- paste(fname("p"), v$name)
    r <- maths_call(spec$p(x, pars, v$lower, v$log))
    t <- tol("p", dist, v$name)
    ref <- NA_real_
    err <- NA_real_
    how <- NULL
    if (inside && !r$failed && !is.null(t)) {
      o <- dist_error(dist, "p", x, pars, v$lower, v$log, r$value, t)
      ref <- o[[1]]
      err <- o[[2]]
      t <- dist_tol(t, ref, v$log, dist, x, pars)
      if (!is.na(ref) && (is.na(err) || err > t)) how <- maths_how(r$value, ref)
    }
    if (r$failed) how <- if (r$slow) "slow" else "error"
    cls <- dist_class(spec, pars, if (is.finite(ref)) ref, v$log)
    add(out = pname, fp = fname("p"), value = r$value, reference = ref, err = err, tol = t, how = how, class = cls, warnings = r$warnings)

    # q at the reference probability, when it is strictly inside (0, 1)
    # a p below DBL_MIN has lost its relative precision (C11 7.12.1p6):
    # its quantile is compared between platforms only
    # t is p's tolerance as judged above, with dist_tol()'s share: off the
    # log scale R's p(x) = 2e-229 may be 1e-13 off, and q() of it is still x
    open01 <- function(p) is.finite(p) && (if (v$log) p < 0 else p >= .Machine$double.xmin && p < 1)
    qname <- paste(fname("q"), v$name)
    tq <- tol("q", dist, v$name)
    if (inside && open01(ref) && !is.null(tq) && !slow) {
      rq <- maths_call(spec$q(ref, pars, v$lower, v$log))
      slow <- rq$slow
      j <- q_judge(dist, pars, v, ref, rq, sup, tq, t)
      add(out = qname, fp = fname("q"), value = rq$value, reference = j$best, err = j$err, tol = tq, how = j$how,
        class = dist_class(spec, pars, ref, v$log), warnings = rq$warnings)
    }

    # q(p(x)) with R's own p, judged the same way: the quantile of the
    # p R gave (x itself unless p is ambiguous within its rounding)
    rtname <- paste0(fname("q"), "(", fname("p"), ") ", v$name)
    trt <- tol("roundtrip", dist, v$name)
    pr <- r$value
    if (inside && !r$failed && open01(pr) && !is.null(trt) && !slow) {
      rr <- maths_call(spec$q(pr, pars, v$lower, v$log))
      slow <- rr$slow
      j <- q_judge(dist, pars, v, pr, rr, sup, trt, t)
      add(out = rtname, fp = fname("q"), value = rr$value, reference = j$best, err = j$err, tol = trt, how = j$how,
        class = dist_class(spec, pars, pr, v$log), warnings = rr$warnings)
    }
  }
  # documented: judged within tolerance but not bit for bit the
  # reference (a quantile outside its doubles has none), or past it
  # with R's own warning; compare.R then accepts platform differences
  # there, as libms differ in the last bits
  lapply(out, function(o) {
    o$documented <- FALSE
    if (!is.null(o$how) && length(o$warnings) && accuracy_warning(o$warnings)) {
      o$how <- NULL
      o$documented <- TRUE
    } else if (is.null(o$how) && !is.na(o$err) &&
      !(length(o$reference) == 1L && identical(o$value, o$reference))) {
      o$documented <- TRUE
    }
    o
  })
}

# --- Reporting -----------------------------------------------------------

`%||%` <- function(a, b) if (is.null(a)) b else a

# Each result goes to the Stage 9 comparison (platform_output(),
# harnesses/lib/platform.R) with its reference, and is marked documented
# when R's value is not the reference but within the tolerance, or past
# it with R's own accuracy warning: platforms may differ there. Every
# failing result gives one fingerprint line, "<function>: <how>:
# <class>", the function without its tail and scale (fp; a quantile's
# check and its round trip share theirs), so that one bug is a few
# fingerprints rather than one per tail, scale and check.
maths_report <- function(results) {
  failed <- character()
  for (o in results) {
    ref <- o$reference
    args <- list(o$out, o$value,
      check = o$fp %||% o$out,
      documented = if (isTRUE(o$documented)) "within the tolerance, or R's own accuracy warning",
      class = o$class
    )
    # platform_output() takes a missing reference as none
    if (length(ref) == 1L && !is.na(ref)) args$reference <- ref
    do.call(platform_output, args)
    if (!is.null(o$how)) failed <- c(failed, paste(o$fp %||% o$out, o$how, o$class, sep = ": "))
  }
  if (length(failed)) {
    stop(errorCondition(paste(unique(failed), collapse = "\n"), class = "check_failure"))
  }
  invisible()
}
