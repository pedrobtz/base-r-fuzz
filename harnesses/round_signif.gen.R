# Inputs for round_signif.R: bytes 1-8 x, a little-endian double; bytes
# 9-10 the digits, a little-endian signed 16-bit integer; byte 11 how
# the digits are passed (see the harness).
#
# x is drawn from decimal ties and their neighbours ((2m + 1) / (2 *
# 10^d), a few ulps either way), powers of ten and their neighbours,
# halves, random doubles, subnormals and values near DBL_MAX. Only
# runif(), sample() and exact arithmetic are used (10^d by repeated
# multiplication, exact to 10^22), so the inputs are the same on every
# platform.

platform_inputs <- 600L

p10 <- function(d) {
  r <- 1
  for (i in seq_len(d)) r <- r * 10
  r
}

# x moved by k ulps, through its bits.
step_ulps <- function(x, k) {
  if (!is.finite(x) || k == 0L) {
    return(x)
  }
  b <- as.integer(writeBin(x, raw(), size = 8L, endian = "little"))
  carry <- k
  for (i in 1:8) {
    v <- b[[i]] + carry
    b[[i]] <- v %% 256L
    carry <- v %/% 256L
    if (carry == 0L) break
  }
  y <- readBin(as.raw(b), "double", size = 8L, endian = "little")
  if (is.finite(y)) y else x
}

draw_x <- function() {
  k <- sample.int(8L, 1L)
  x <- switch(k,
    {
      d <- sample(0:15, 1L)
      m <- floor(stats::runif(1L) * p10(sample(1:6, 1L)))
      (2 * m + 1) / (2 * p10(d))
    },
    p10(sample(0:22, 1L)) / p10(sample(0:22, 1L)),
    floor(stats::runif(1L) * 2^20) + 0.5,
    (stats::runif(1L) - 0.5) * 2^sample(-80:80, 1L),
    2^sample(-1074:-1022, 1L) * stats::runif(1L, 1, 2),
    .Machine$double.xmax / 2^sample(0:8, 1L),
    2^sample(-1022:1023, 1L) * stats::runif(1L, 1, 2),
    sample(c(0, -0, 1, 0.5, 2.5, -2.5, NA, NaN, Inf), 1L)
  )
  x <- x * sample(c(1, -1), 1L, prob = c(0.7, 0.3))
  step_ulps(x, sample(-3:3, 1L, prob = c(1, 1, 2, 6, 2, 1, 1)))
}

generate <- function(n) {
  lapply(seq_len(n), function(i) {
    x <- draw_x()
    digits <- if (stats::runif(1L) < 0.85) sample(-6:20, 1L) else sample(-340:340, 1L)
    mode <- sample(0:255, 1L)
    c(
      writeBin(x, raw(), size = 8L, endian = "little"),
      writeBin(as.integer(digits), raw(), size = 2L, endian = "little"),
      as.raw(mode)
    )
  })
}

describe <- function(bytes) {
  if (length(bytes) < 11L) {
    return(paste0("0x", paste(format(bytes), collapse = "")))
  }
  x <- readBin(bytes[1:8], "double", size = 8L, endian = "little")
  d <- readBin(bytes[9:10], "integer", size = 2L, endian = "little", signed = TRUE)
  sprintf("x = %.17g, digits %d, mode %d", x, d, as.integer(bytes[[11L]]))
}
