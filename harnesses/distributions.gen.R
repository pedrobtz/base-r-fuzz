# Inputs for distributions.R: byte 1 the distribution (its index in
# dist_specs, harnesses/lib/maths.R, modulo their number), then x and
# three parameters as little-endian doubles (bytes 2-33).
#
# Parameters are drawn per distribution from ordinary values, small and
# large ones (2^-20 to 2^30), and the points where an algorithm changes
# branch (shape near 1, df 1 and 2, prob near 0 and 1). x is drawn from
# the centre, the tails out to where the log tail probability is about
# -1e6, and the support's edges. Only runif(), sample(), sqrt() and
# exact powers of two are used, so the inputs are the same on every
# platform (2^runif() would go through the C library's pow()).

platform_inputs <- 400L

sys.source(file.path("harnesses", "lib", "maths.R"), envir = environment())

# exact 2^k for integer k, times a uniform mantissa
mant <- function(lo, hi) stats::runif(1L, 1, 2) * 2^sample(lo:hi, 1L)
pick <- function(...) {
  f <- list(...)
  f[[sample.int(length(f), 1L)]]()
}
sgn <- function() sample(c(-1, 1), 1L)

# a positive parameter: ordinary, small, large, near 1, or a whole number
par_pos <- function() {
  pick(
    function() stats::runif(1L, 0.5, 20),
    function() mant(-20, -1),
    function() mant(1, 30),
    function() 1 + sgn() * 2^-sample(1:50, 1L),
    function() as.double(sample(1:30, 1L)),
    function() sample(c(0.5, 1, 2, 3), 1L)
  )
}
par_prob <- function() {
  pick(
    function() stats::runif(1L),
    function() mant(-60, -2),
    function() 1 - mant(-53, -2),
    function() sample(c(0.5, 0.25, 0.1), 1L)
  )
}
# counts to 2^26: beyond, the oracle's sums and continued fractions
# run past its time budget
whole_n <- function() floor(pick(function() stats::runif(1L, 1, 50), function() mant(5, 26)))
# z in standard deviations: centre, tails, far tails (|z| to about 1400)
z_draw <- function() {
  pick(
    function() stats::runif(1L, -4, 4),
    function() sgn() * stats::runif(1L, 4, 40),
    function() sgn() * mant(5, 10),
    function() sgn() * mant(-60, -2)
  )
}
# a positive x around a scale s: from far below to far above it
x_pos <- function(s) {
  s * pick(
    function() stats::runif(1L, 0, 3),
    function() mant(-60, -1),
    function() mant(1, 12),
    function() 2^-sample(100:1074, 1L)
  )
}

draw_one <- function(dist) {
  pars <- c(0, 0, 0)
  x <- 0
  switch(dist,
    norm = ,
    logis = ,
    cauchy = {
      pars[1] <- pick(function() 0, function() sgn() * mant(-10, 20))
      pars[2] <- pick(function() 1, par_pos)
      x <- pars[1] + pars[2] * z_draw()
      if (dist == "cauchy" && stats::runif(1L) < 0.2) x <- sgn() * mant(20, 1000)
    },
    lnorm = {
      pars[1] <- pick(function() 0, function() sgn() * stats::runif(1L, 0, 20))
      pars[2] <- pick(function() 1, par_pos)
      x <- x_pos(1)
    },
    gamma = ,
    chisq = {
      pars[1] <- par_pos()
      pars[2] <- if (dist == "gamma") pick(function() 1, par_pos) else 0
      s <- pars[1] * (if (dist == "gamma") pars[2] else 1)
      x <- x_pos(s)
    },
    beta = {
      pars[1] <- par_pos()
      pars[2] <- par_pos()
      x <- pick(
        function() stats::runif(1L),
        function() mant(-1000, -2),
        function() 1 - mant(-53, -2)
      )
    },
    t = {
      pars[1] <- pick(par_pos, function() mant(20, 60))
      x <- pick(function() stats::runif(1L, -5, 5), function() sgn() * mant(-40, 60))
    },
    f = {
      pars[1] <- par_pos()
      pars[2] <- par_pos()
      x <- x_pos(1)
    },
    exp = {
      pars[1] <- par_pos()
      x <- x_pos(1 / pars[1])
    },
    weibull = {
      pars[1] <- pick(par_pos, function() mant(-8, 6))
      pars[2] <- pick(function() 1, par_pos)
      x <- x_pos(pars[2])
    },
    unif = {
      pars[1] <- pick(function() 0, function() sgn() * mant(-10, 20))
      pars[2] <- pars[1] + par_pos()
      x <- pars[1] + (pars[2] - pars[1]) * stats::runif(1L, -0.2, 1.2)
    },
    binom = {
      pars[1] <- whole_n()
      pars[2] <- par_prob()
      m <- pars[1] * pars[2]
      x <- floor(pick(
        function() stats::runif(1L, 0, pars[1] + 1),
        function() m + stats::runif(1L, -6, 6) * sqrt(m * (1 - pars[2]) + 1),
        function() sample(c(0, 1, 2, pars[1] - 1, pars[1]), 1L)
      ))
      x <- min(max(x, 0), pars[1])
    },
    pois = {
      pars[1] <- pick(par_pos, function() mant(-40, -10))
      if (pars[1] > 2^26) pars[1] <- mant(1, 26)
      x <- floor(pick(
        function() pars[1] + stats::runif(1L, -8, 8) * sqrt(pars[1] + 1),
        function() stats::runif(1L, 0, 20),
        function() pars[1] * mant(-3, 6)
      ))
      x <- max(x, 0)
    },
    nbinom = ,
    nbinom_mu = {
      pars[1] <- par_pos()
      pars[2] <- if (dist == "nbinom") par_prob() else par_pos()
      m <- if (dist == "nbinom") pars[1] * (1 - pars[2]) / pars[2] else pars[2]
      if (!is.finite(m) || m > 2^40) m <- 2^40
      x <- floor(pick(
        function() m * stats::runif(1L, 0, 3),
        function() m + stats::runif(1L, -8, 8) * sqrt(m * (1 + m / pars[1]) + 1),
        function() stats::runif(1L, 0, 20)
      ))
      x <- max(x, 0)
    },
    geom = {
      pars[1] <- par_prob()
      m <- (1 - pars[1]) / pars[1]
      x <- floor(pick(function() m * stats::runif(1L, 0, 4), function() stats::runif(1L, 0, 50), function() m * mant(1, 8)))
      x <- min(max(x, 0), 2^52)
    },
    hyper = {
      pars[1] <- floor(pick(function() stats::runif(1L, 1, 60), function() mant(5, 16)))
      pars[2] <- floor(pick(function() stats::runif(1L, 1, 60), function() mant(5, 16)))
      pars[3] <- floor(stats::runif(1L, 1, pars[1] + pars[2] + 1))
      lo <- max(0, pars[3] - pars[2])
      hi <- min(pars[3], pars[1])
      x <- floor(stats::runif(1L, lo, hi + 1))
    }
  )
  # now and then a boundary or non-finite parameter or x: R's definitions
  if (stats::runif(1L) < 0.03) {
    i <- sample.int(4L, 1L)
    v <- sample(c(0, -1, Inf, -Inf, NaN, 1), 1L)
    if (i == 4L) x <- v else pars[i] <- v
  }
  c(x, pars)
}

generate <- function(n) {
  lapply(seq_len(n), function(i) {
    k <- sample.int(length(dist_names), 1L)
    v <- draw_one(dist_names[[k]])
    c(as.raw(k - 1L), writeBin(as.double(v), raw(), size = 8L, endian = "little"))
  })
}

describe <- function(bytes) {
  if (length(bytes) < 33L) {
    return(paste0("0x", paste(format(bytes), collapse = "")))
  }
  k <- as.integer(bytes[[1L]]) %% length(dist_names) + 1L
  v <- readBin(bytes[2:33], "double", 4L, size = 8L, endian = "little")
  sprintf("%s: x = %.17g, parameters %s", dist_names[[k]], v[1], paste(sprintf("%.17g", v[-1][seq_len(dist_specs[[k]]$n)]), collapse = ", "))
}
