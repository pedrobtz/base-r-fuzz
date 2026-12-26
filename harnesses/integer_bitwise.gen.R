# Inputs for integer_bitwise: two little-endian ints, a shift byte and a
# mode byte (see harnesses/integer_bitwise.R).
#
# The ints are mostly ones whose bits matter: 0, -1, powers of two and
# their neighbours, the ends of the range, NA, then uniform bits.

int_bytes <- function(x) writeBin(as.integer(x), raw(), size = 4L, endian = "little")

some_int <- function() {
  if (stats::runif(1L) < 0.4) {
    return(as.raw(sample.int(256L, 4L, replace = TRUE) - 1L))
  }
  k <- sample(0:30, 1L)
  v <- switch(sample.int(6L, 1L),
    sample(c(0, -1, 1), 1L),
    sample(c(1, -1), 1L) * 2^k,
    sample(c(1, -1), 1L) * (2^k + sample(c(-1, 1), 1L)),
    sample(c(2^31 - 1, -(2^31 - 1)), 1L),
    NA,
    sample(-100:100, 1L)
  )
  if (is.na(v)) int_bytes(NA_integer_) else int_bytes(v)
}

generate <- function(n) {
  lapply(seq_len(n), function(i) {
    shift <- if (stats::runif(1L) < 0.8) sample(4:35, 1L) else sample(c(0:3, 36:40), 1L)
    c(some_int(), some_int(), as.raw(shift), as.raw(sample(0:255, 1L)))
  })
}

describe <- function(bytes) {
  if (length(bytes) < 10L) {
    return(paste0("0x", paste(format(bytes), collapse = "")))
  }
  a <- readBin(bytes[1:4], "integer", size = 4L, endian = "little")
  b <- readBin(bytes[5:8], "integer", size = 4L, endian = "little")
  nb <- as.integer(bytes[[9L]])
  n <- if (nb %% 41L == 40L) NA else nb %% 41L - 4L
  sprintf("a %s, b %s, n %s, mode 0x%s", a, b, n, format(bytes[[10L]]))
}
