# Inputs for bessel.R: byte 1 the function (its index in bessel_kinds,
# harnesses/lib/maths.R, modulo their number: J, Y, I, I scaled, K, K
# scaled), then x and the order nu as little-endian doubles (bytes
# 2-17).
#
# x is drawn from (0, 2), (0, 30), (30, 300), (300, 5000), tiny values
# to 2^-40, (5000, 1e5), and around 705.342, where unscaled besselK()
# and besselI() stop. nu is drawn from the integers 0 to 20, (0, 10),
# (-10, 0), the negative integers, (10, 200), and integers give or
# take 2^-50 to 2^-5. Only runif(), sample() and exact powers of two
# are used, so the inputs are the same on every platform.

platform_inputs <- 400L

sys.source(file.path("harnesses", "lib", "maths.R"), envir = environment())

draw_x <- function() {
  switch(sample.int(7L, 1L),
    stats::runif(1L, 0, 2),
    stats::runif(1L, 0, 30),
    stats::runif(1L, 30, 300),
    stats::runif(1L, 300, 5000),
    stats::runif(1L) * 2^sample(-40:-1, 1L),
    stats::runif(1L, 5000, 1e5),
    stats::runif(1L, 690, 760)
  )
}
draw_nu <- function() {
  switch(sample.int(6L, 1L),
    as.double(sample(0:10, 1L)),
    stats::runif(1L, 0, 10),
    stats::runif(1L, -10, 0),
    -as.double(sample(1:10, 1L)),
    stats::runif(1L, 10, 200),
    sample(0:20, 1L) + sample(c(-1, 1), 1L) * 2^sample(-50:-5, 1L)
  )
}

generate <- function(n) {
  lapply(seq_len(n), function(i) {
    k <- sample.int(length(bessel_kinds), 1L)
    v <- c(draw_x(), draw_nu())
    # now and then a non-finite or boundary argument: R's definitions
    if (stats::runif(1L) < 0.03) v[sample.int(2L, 1L)] <- sample(c(0, -1, Inf, -Inf, NaN), 1L)
    c(as.raw(k - 1L), writeBin(as.double(v), raw(), size = 8L, endian = "little"))
  })
}

describe <- function(bytes) {
  if (length(bytes) < 17L) {
    return(paste0("0x", paste(format(bytes), collapse = "")))
  }
  kind <- bessel_kinds[[as.integer(bytes[[1L]]) %% length(bessel_kinds) + 1L]]
  v <- readBin(bytes[2:17], "double", 2L, size = 8L, endian = "little")
  sprintf("bessel%s(x = %.17g, nu = %.17g)", kind, v[1], v[2])
}
