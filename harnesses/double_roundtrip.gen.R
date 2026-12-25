# Inputs for double_roundtrip: 8 bytes, a little-endian double.
#
# Uniform random bytes hit every binary exponent equally, so subnormals
# (1 in 2048) and the top decade near DBL_MAX (about 1 in 600) are rare.
# Part of each batch goes to those classes and to short decimals, the
# values people actually type, which uniform bits almost never give.

double_bytes <- function(x) writeBin(x, raw(), size = 8L, endian = "little")

random_bits <- function() as.raw(sample.int(256L, 8L, replace = TRUE) - 1L)

# Exponent field 0, mantissa random: a subnormal.
subnormal <- function() {
  b <- random_bits()
  b[8] <- as.raw(sample(c(0x00, 0x80), 1L))
  b[7] <- b[7] & as.raw(0x0f)
  b
}

# Values in [1e308, DBL_MAX].
near_max <- function() {
  x <- 1e308 + stats::runif(1L) * (.Machine$double.xmax - 1e308)
  double_bytes(sample(c(-1, 1), 1L) * x)
}

# A decimal of 1 to 17 digits at a random decade, read by the C runtime so
# that the double is the correctly rounded one.
short_decimal <- function() {
  digits <- sample.int(17L, 1L)
  mantissa <- paste(sample(0:9, digits, replace = TRUE), collapse = "")
  text <- sprintf("%s.%se%d", substr(mantissa, 1L, 1L), substring(mantissa, 2L),
    sample(-307:307, 1L))
  double_bytes(oracle::c_strtod(text))
}

generate <- function(n) {
  kinds <- sample(
    c("bits", "subnormal", "near_max", "short_decimal"), n,
    replace = TRUE, prob = c(0.6, 0.1, 0.1, 0.2)
  )
  lapply(kinds, function(kind) {
    switch(kind,
      bits = random_bits(),
      subnormal = subnormal(),
      near_max = near_max(),
      short_decimal = short_decimal()
    )
  })
}

# How the summary shows an input: its bits and the C runtime's %.17g.
describe <- function(bytes) {
  if (length(bytes) < 8L) {
    return(paste0("0x", paste(format(bytes), collapse = "")))
  }
  x <- readBin(bytes[1:8], "double", size = 8L, endian = "little")
  sprintf(
    "0x%s (%s)", paste(format(rev(bytes[1:8])), collapse = ""),
    oracle::c_snprintf("%.17g", x)
  )
}
