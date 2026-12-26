# 32-bit integers in plain double arithmetic, for the integer harnesses.
#
# R's integer is a 32-bit two's-complement int with INT_MIN taken for
# NA_integer_, so the values are -(2^31 - 1) to 2^31 - 1. Every value
# here, and every sum, difference or quotient of two of them, is exact
# in a double. A product may not be, but it is correctly rounded, which
# is enough to tell whether it is in range (see int_result()).

int_max <- 2^31 - 1

# A little-endian 4-byte int: NA_integer_ when its bits are INT_MIN.
read_int32 <- function(bytes) {
  readBin(bytes, "integer", size = 4L, endian = "little")
}

# An exact value (a double) as R's integer: NA outside the range.
int_result <- function(v) {
  if (is.na(v) || abs(v) > int_max) NA_integer_ else as.integer(v)
}

# The two's-complement bits of an int as an unsigned value 0 to 2^32 - 1,
# and back. The bits of INT_MIN come back as NA_integer_.
to_unsigned <- function(x) {
  x <- as.double(x)
  if (x < 0) x + 2^32 else x
}
from_unsigned <- function(u) {
  int_result(if (u >= 2^31) u - 2^32 else u)
}

# The 32 bits of an unsigned value, least significant first, and back.
bits_of <- function(u) {
  (u %/% 2^(0:31)) %% 2
}
value_of_bits <- function(b) {
  sum(b * 2^(0:31))
}

# Input classes of one int: coarse, by size and sign, never the value.
int_class <- function(x) {
  if (is.na(x)) {
    return("NA")
  }
  a <- abs(as.double(x))
  sign <- if (x < 0) "negative" else "positive"
  if (a == 0) {
    "zero"
  } else if (a >= 2^31 - 2^16) {
    paste("near", if (x < 0) "-INT_MAX" else "INT_MAX")
  } else if (a < 2^16) {
    paste("small", sign)
  } else {
    paste("large", sign)
  }
}
