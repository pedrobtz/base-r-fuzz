# Inputs for integer_format: two little-endian ints, then a conversion,
# flags, a width, a precision and a big.mark byte (see
# harnesses/integer_format.R).
#
# The ints crowd where digits change: 0, powers of ten and their
# neighbours (where a big.mark appears), the ends of the range and NA.

int_bytes <- function(x) writeBin(as.integer(x), raw(), size = 4L, endian = "little")

some_int <- function() {
  v <- switch(sample.int(5L, 1L),
    sample(-1000:1000, 1L),
    sample(c(-1, 1), 1L) * (10^sample(1:9, 1L) + sample(-2:1, 1L)),
    sample(c(-1, 1), 1L) * (2^31 - sample(1:3, 1L)),
    floor(stats::runif(1L, -2^31 + 1, 2^31)),
    NA
  )
  if (is.na(v)) int_bytes(NA_integer_) else int_bytes(v)
}

spec_bytes <- function() {
  width <- if (stats::runif(1L) < 0.3) 0L else sample.int(31L, 1L)
  precision <- if (stats::runif(1L) < 0.6) 16L else sample(0:15, 1L)
  flags <- if (stats::runif(1L) < 0.3) 0L else sample(0:31, 1L)
  as.raw(c(sample(0:4, 1L), flags, width, precision, sample(0:255, 1L)))
}

generate <- function(n) {
  lapply(seq_len(n), function(i) c(some_int(), some_int(), spec_bytes()))
}

describe <- function(bytes) {
  if (length(bytes) < 13L) {
    return(paste0("0x", paste(format(bytes), collapse = "")))
  }
  x <- readBin(bytes[1:4], "integer", size = 4L, endian = "little")
  y <- readBin(bytes[5:8], "integer", size = 4L, endian = "little")
  b <- as.integer(bytes[9:13])
  precision <- b[[4L]] %% 17L
  fmt <- paste0(
    "%", paste(c("-", "+", " ", "#", "0")[bitwAnd(b[[2L]], bitwShiftL(1L, 0:4)) != 0L], collapse = ""),
    if (b[[3L]] %% 32L > 0L) b[[3L]] %% 32L,
    if (precision != 16L) paste0(".", precision),
    c("d", "i", "o", "x", "X")[[b[[1L]] %% 5L + 1L]]
  )
  mark <- c("", "", "", "", ",", " ", "'", "_")[[b[[5L]] %% 8L + 1L]]
  interval <- c(3L, 3L, 3L, 1L, 2L, 4L)[[(b[[5L]] %/% 8L) %% 6L + 1L]]
  sprintf("x %s, y %s, \"%s\", big.mark \"%s\" every %d", x, y, fmt, mark, interval)
}
