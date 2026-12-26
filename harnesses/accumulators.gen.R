# Inputs for accumulators.R: byte 1 the type (even: double, odd:
# integer), then 8 bytes per double element or 4 per integer element,
# little-endian.
#
# Elements are drawn from pools that make long double matter: values
# near DBL_MAX and 2^1023 whose sums pass DBL_MAX, a large value with
# small ones (1, 2^-53, 2^-64, 2^-65, the bits a long double keeps and a
# double drops), cancellations (x, small, -x), products that leave the
# double range and come back, subnormals, integers past 2^53, and a few
# NA, NaN and Inf. Only runif() and powers of two are used, so the inputs
# are the same on every platform (rnorm() goes through the C library's log()).

platform_inputs <- 400L

double_pool <- function() {
  m <- .Machine$double.xmax
  k <- sample.int(12L, 1L)
  switch(k,
    m * (1 - sample(0:4, 1L) * 2^-53) * sample(c(1, -1), 1L, prob = c(0.8, 0.2)),
    2^sample(900:1023, 1L) * (1 + sample(0:15, 1L) / 16),
    sample(c(1, 2^-53, 2^-52, 2^-64, 2^-65, 2^-11, 3, 1 / 3, 0.1), 1L) * sample(c(1, -1), 1L),
    2^sample(-1074:-1000, 1L),
    sample(c(0, -0), 1L),
    2^53 + sample(-3:3, 1L),
    round((stats::runif(1L) - 0.5) * 10^sample(0:16, 1L)),
    (stats::runif(1L) - 0.5) * 2^sample(-60:60, 1L),
    2^sample(-1022:1023, 1L) * stats::runif(1L, 1, 2) * sample(c(1, -1), 1L),
    2^sample(c(-600:-500, 500:600), 1L) * (1 + sample(0:7, 1L) / 8),
    1 + sample(1:8, 1L) * 2^-sample(50:66, 1L),
    sample(c(NA, NaN, Inf, -Inf, 1), 1L, prob = c(0.2, 0.2, 0.2, 0.2, 0.2))
  )
}

generate <- function(n) {
  lapply(seq_len(n), function(i) {
    if (stats::runif(1L) < 0.25) {
      len <- sample(c(1:12, 50L, 200L), 1L)
      x <- sample(c(
        .Machine$integer.max, -.Machine$integer.max, 2^20, 46341L, 3L, 7L, 1L, -1L, 0L,
        65536L, 2147483647L - 1L, NA_integer_
      ), len, replace = TRUE, prob = c(3, 3, 2, 2, 2, 2, 2, 2, 1, 2, 2, 0.3))
      x <- as.integer(x)
      return(c(as.raw(1L), writeBin(x, raw(), size = 4L, endian = "little")))
    }
    len <- sample(c(0:12, 20L, 64L, 300L), 1L, prob = c(1, rep(4, 12), 2, 1, 0.5))
    x <- vapply(seq_len(len), function(j) double_pool(), 0)
    # A cancellation: x, small ones, -x.
    if (len >= 3L && stats::runif(1L) < 0.3) {
      x[[len]] <- -x[[1L]]
    }
    c(as.raw(0L), writeBin(as.double(x), raw(), size = 8L, endian = "little"))
  })
}

describe <- function(bytes) {
  if (!length(bytes)) {
    return("empty")
  }
  if (as.integer(bytes[[1L]]) %% 2L == 1L) {
    x <- readBin(bytes[-1L], "integer", (length(bytes) - 1L) %/% 4L, size = 4L, endian = "little")
    shown <- paste(head(x, 6L), collapse = ", ")
    return(sprintf("integer[%d]: %s%s", length(x), shown, if (length(x) > 6L) ", ..." else ""))
  }
  x <- readBin(bytes[-1L], "double", (length(bytes) - 1L) %/% 8L, size = 8L, endian = "little")
  shown <- paste(vapply(head(x, 4L), function(v) sprintf("%.17g", v), ""), collapse = ", ")
  sprintf("double[%d]: %s%s", length(x), shown, if (length(x) > 4L) ", ..." else "")
}
