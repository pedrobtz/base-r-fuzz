# Inputs for double_format: a little-endian double, then a conversion,
# a precision, flags and a width (see harnesses/double_format.R).
#
# The doubles mix uniform bits with the rare classes, as in
# double_roundtrip.gen.R, plus halfway decimals at short precisions,
# where %.<p>e and %.<p>f must round ties in the binary value correctly.
# Precisions favour 0 to 17, where C fixes every digit.

double_bytes <- function(x) writeBin(x, raw(), size = 8L, endian = "little")

random_bits <- function() as.raw(sample.int(256L, 8L, replace = TRUE) - 1L)

subnormal <- function() {
  b <- random_bits()
  b[8] <- as.raw(sample(c(0x00, 0x80), 1L))
  b[7] <- b[7] & as.raw(0x0f)
  b
}

near_max <- function() {
  x <- 1e308 + stats::runif(1L) * (.Machine$double.xmax - 1e308)
  double_bytes(sample(c(-1, 1), 1L) * x)
}

short_decimal <- function() {
  digits <- sample.int(17L, 1L)
  mantissa <- paste(sample(0:9, digits, replace = TRUE), collapse = "")
  text <- sprintf("%s.%se%d", substr(mantissa, 1L, 1L), substring(mantissa, 2L),
    sample(-307:307, 1L))
  double_bytes(oracle::c_strtod(text))
}

# Values whose decimal expansion ends in 5 at a short precision: k/2^j
# for small j, scaled, which %.<p>f must round by the exact binary value.
dyadic <- function() {
  j <- sample.int(12L, 1L)
  k <- sample.int(2L^j, 1L) * 2 - 1
  double_bytes(sample(c(-1, 1), 1L) * (k / 2^(j + 1)) * 10^sample(0:6, 1L))
}

spec_bytes <- function() {
  precision <- if (stats::runif(1L) < 0.8) sample(0:17, 1L) else sample(c(18:40, 41L), 1L)
  width <- if (stats::runif(1L) < 0.6) 0L else sample.int(31L, 1L)
  flags <- if (stats::runif(1L) < 0.5) 0L else sample.int(31L, 1L)
  as.raw(c(sample.int(5L, 1L) - 1L, precision, flags, width))
}

generate <- function(n) {
  kinds <- sample(
    c("bits", "subnormal", "near_max", "short_decimal", "dyadic"), n,
    replace = TRUE, prob = c(0.5, 0.1, 0.1, 0.2, 0.1)
  )
  lapply(kinds, function(kind) {
    c(switch(kind,
      bits = random_bits(),
      subnormal = subnormal(),
      near_max = near_max(),
      short_decimal = short_decimal(),
      dyadic = dyadic()
    ), spec_bytes())
  })
}

# How the summary shows an input: its bits, the C runtime's %.17g and the
# fuzzed format.
describe <- function(bytes) {
  if (length(bytes) < 12L) {
    return(paste0("0x", paste(format(bytes), collapse = "")))
  }
  x <- readBin(bytes[1:8], "double", size = 8L, endian = "little")
  b <- as.integer(bytes[9:12])
  precision <- b[[2L]] %% 42L
  fmt <- paste0(
    "%", paste(c("-", "+", " ", "#", "0")[bitwAnd(b[[3L]], bitwShiftL(1L, 0:4)) != 0L], collapse = ""),
    if (b[[4L]] %% 32L > 0L) b[[4L]] %% 32L,
    if (precision != 41L) paste0(".", precision),
    c("e", "E", "f", "g", "G")[[b[[1L]] %% 5L + 1L]]
  )
  sprintf(
    "0x%s (%s) \"%s\"", paste(format(rev(bytes[1:8])), collapse = ""),
    oracle::c_snprintf("%.17g", x), fmt
  )
}
