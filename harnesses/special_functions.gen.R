# Inputs for special_functions.R: byte 1 the function (its index in
# special_fns, harnesses/lib/maths.R, modulo their number), then x and
# y as little-endian doubles (bytes 2-17; y is beta's and lbeta's b).
#
# x is drawn from (-20, 20), small and tiny values (to 2^-60 and the
# subnormals), negative values to -256 and near the negative integers,
# large values to 2^1023, and the neighbourhoods of 1 and 2 (the roots
# of lgamma). log1p takes values in (-1, 0) as well, expm1 values to
# +-720. Only runif(), sample() and exact powers of two are used, so
# the inputs are the same on every platform.

platform_inputs <- 400L

sys.source(file.path("harnesses", "lib", "maths.R"), envir = environment())

sgn <- function() sample(c(-1, 1), 1L)
draw_x <- function() {
  switch(sample.int(9L, 1L),
    stats::runif(1L, -20, 20),
    stats::runif(1L, 0, 2) * 2^sample(-60:10, 1L),
    -stats::runif(1L, 0, 1) * 2^sample(0:8, 1L),
    stats::runif(1L, 0, 1) * 2^sample(0:1023, 1L),
    sample(1:200, 1L) + sgn() * stats::runif(1L) * 2^sample(-50:-1, 1L),
    -sample(1:200, 1L) + sgn() * stats::runif(1L) * 2^sample(-50:-1, 1L),
    1 + (stats::runif(1L) - 0.5) * 2^sample(-52:-1, 1L),
    2 + (stats::runif(1L) - 0.5) * 2^sample(-52:-1, 1L),
    stats::runif(1L, 0, 1) * 2^sample(-1074:-1000, 1L)
  )
}

draw_one <- function(fn) {
  x <- draw_x()
  y <- 0
  if (fn %in% c("beta", "lbeta")) {
    x <- abs(x)
    y <- abs(draw_x())
  }
  if (fn == "log1p") x <- if (stats::runif(1L) < 0.3) -stats::runif(1L) * 2^-sample(0:60, 1L) else abs(x)
  if (fn == "expm1") x <- sgn() * min(abs(x), 720) * (if (stats::runif(1L) < 0.4) 2^-sample(0:60, 1L) else 1)
  # now and then a non-finite or boundary argument: R's definitions
  if (stats::runif(1L) < 0.03) {
    v <- sample(c(0, -1, Inf, -Inf, NaN, NA), 1L)
    if (stats::runif(1L) < 0.5) x <- v else y <- v
  }
  c(x, y)
}

generate <- function(n) {
  lapply(seq_len(n), function(i) {
    k <- sample.int(length(special_fns), 1L)
    c(as.raw(k - 1L), writeBin(as.double(draw_one(special_fns[[k]])), raw(), size = 8L, endian = "little"))
  })
}

describe <- function(bytes) {
  if (length(bytes) < 17L) {
    return(paste0("0x", paste(format(bytes), collapse = "")))
  }
  fn <- special_fns[[as.integer(bytes[[1L]]) %% length(special_fns) + 1L]]
  v <- readBin(bytes[2:17], "double", 2L, size = 8L, endian = "little")
  if (fn %in% c("beta", "lbeta")) sprintf("%s(%.17g, %.17g)", fn, v[1], v[2]) else sprintf("%s(%.17g)", fn, v[1])
}
