# Inputs for integer_arith: three little-endian ints (see
# harnesses/integer_arith.R).
#
# The ints crowd where results overflow: near +-(2^31 - 1), near half of
# it (sums), near 46341 = ceiling(sqrt(2^31)) and other factor pairs of
# 2^31 (products), and at 0, +-1 and NA (division).

int_bytes <- function(x) writeBin(as.integer(x), raw(), size = 4L, endian = "little")

some_int <- function() {
  s <- sample(c(1, -1), 1L)
  v <- switch(sample.int(7L, 1L),
    s * (2^31 - sample(1:4, 1L)),
    s * (2^30 + sample(-2:2, 1L)),
    s * (46341 + sample(-2:1, 1L)),
    s * (2^sample(1:30, 1L) + sample(-1:1, 1L)),
    sample(c(0, 1, -1, NA), 1L),
    sample(-1000:1000, 1L),
    floor(stats::runif(1L, -2^31 + 1, 2^31))
  )
  if (is.na(v)) int_bytes(NA_integer_) else int_bytes(v)
}

generate <- function(n) {
  lapply(seq_len(n), function(i) c(some_int(), some_int(), some_int()))
}

describe <- function(bytes) {
  if (length(bytes) < 12L) {
    return(paste0("0x", paste(format(bytes), collapse = "")))
  }
  v <- readBin(bytes[1:12], "integer", n = 3L, size = 4L, endian = "little")
  sprintf("a %s, b %s, c %s", v[[1L]], v[[2L]], v[[3L]])
}
