# Inputs for decimal_parse: numeric strings, as ASCII bytes.
#
# Each kind aims at a place where a decimal-to-binary conversion goes
# wrong: digits past what the accumulator holds, scaling by large powers
# of ten, the ends of the range, and strings at or next to the midpoint
# between two doubles, where only exact arithmetic gets the rounding
# right. The doubles behind the strings come from a mix of classes, as in
# double_roundtrip.gen.R.

source(file.path("harnesses", "lib", "decimal.R"), local = TRUE)

random_double <- function() {
  kind <- sample(c("bits", "subnormal", "near_max", "near_min", "unit"), 1L,
    prob = c(0.5, 0.15, 0.1, 0.1, 0.15))
  x <- switch(kind,
    bits = readBin(as.raw(sample.int(256L, 8L, replace = TRUE) - 1L), "double", size = 8L, endian = "little"),
    subnormal = stats::runif(1L) * .Machine$double.xmin,
    near_max = .Machine$double.xmax * (1 - stats::runif(1L) * 0.1),
    near_min = .Machine$double.xmin * (1 + stats::runif(1L) * 10),
    unit = stats::runif(1L) * 10^sample(-22:22, 1L)
  )
  x <- abs(x)
  if (!is.finite(x)) .Machine$double.xmax else x
}

digits_of <- function(n) paste(sample(0:9, n, replace = TRUE), collapse = "")

# Writes a decimal (from lib/decimal.R) in one of several layouts:
# scientific, plain with many leading zeros, or with trailing zeros and a
# compensating exponent.
write_dec <- function(a) {
  if (!length(a$d)) return("0")
  digits <- paste(a$d, collapse = "")
  n <- nchar(digits)
  layout <- sample(c("sci", "point_late", "leading_zeros", "trailing_zeros", "integer"), 1L)
  switch(layout,
    sci = sprintf("%s.%se%s%d", substr(digits, 1L, 1L), substring(digits, 2L),
      if (a$e >= 0L) sample(c("", "+"), 1L) else "", a$e),
    point_late = {
      k <- sample.int(n, 1L)
      sprintf("%s.%se%d", substr(digits, 1L, k), substring(digits, k + 1L), a$e - k + 1L)
    },
    leading_zeros = {
      z <- sample.int(400L, 1L)
      sprintf("0.%s%s%sE%d", strrep("0", z), digits, "", a$e + z + 1L)
    },
    trailing_zeros = {
      z <- sample.int(400L, 1L)
      sprintf("%s%se%d", digits, strrep("0", z), a$e - n + 1L - z)
    },
    integer = sprintf("%se%d", digits, a$e - n + 1L)
  )
}

# Truncates a decimal to k significant digits.
dec_trunc <- function(a, k) dec(a$d[seq_len(min(k, length(a$d)))], a$e)

# Near-halfway strings: the exact midpoint between x and the next double
# up, a little above or below it, or cut to 17 to 40 digits.
halfway <- function() {
  x <- random_double()
  if (x >= .Machine$double.xmax) x <- next_down(x)
  m <- dec_mid(dec_exact(x), dec_exact(next_up(x)))
  variant <- sample(c("exact", "above", "below", "cut"), 1L)
  a <- switch(variant,
    exact = m,
    above = dec(c(m$d, integer(sample.int(30L, 1L)), 1L), m$e),
    below = {
      d <- m$d
      d[[length(d)]] <- d[[length(d)]] - 1L
      dec(c(d, rep(9L, sample.int(30L, 1L))), m$e)
    },
    cut = dec_trunc(m, sample(17:40, 1L))
  )
  write_dec(a)
}

# A random decimal with a digit count from a wide spread and an exponent
# near the ends of the range or anywhere in it.
random_decimal <- function() {
  n <- sample(c(sample.int(15L, 1L), sample(16:19, 1L), sample(20:60, 1L),
    sample(300:800, 1L), sample(4940:5100, 1L)), 1L,
    prob = c(0.35, 0.3, 0.2, 0.13, 0.02))
  d <- c(sample.int(9L, 1L), sample(0:9, n - 1L, replace = TRUE))
  e <- sample(c(sample(-330:-300, 1L), sample(300:310, 1L), sample(-300:300, 1L)), 1L)
  write_dec(dec(d, e))
}

# %.17g of a double: the r-bugs#4 round trip.
seventeen <- function() oracle::c_snprintf("%.17g", random_double())

# Hex: from %a, or random hex digits (up to 24, past what an x87 long
# double holds) with a binary exponent near the ends of the range.
hex <- function() {
  if (stats::runif(1L) < 0.4) {
    return(oracle::c_snprintf(sample(c("%a", "%A"), 1L), random_double()))
  }
  n <- sample.int(24L, 1L)
  h <- paste(sample(c(0:9, letters[1:6]), n, replace = TRUE), collapse = "")
  k <- sample.int(n + 1L, 1L) - 1L
  mant <- if (k == n) h else paste0(substr(h, 1L, k), ".", substring(h, k + 1L))
  e <- sample(c(sample(-1140:-1000, 1L), sample(1000:1030, 1L), sample(-1000:1000, 1L)), 1L)
  sprintf("0%s%s%s", sample(c("x", "X"), 1L), mant,
    if (stats::runif(1L) < 0.9) sprintf("%s%d", sample(c("p", "P"), 1L), e) else "")
}

generate <- function(n) {
  kinds <- sample(c("seventeen", "halfway", "random", "hex"), n,
    replace = TRUE, prob = c(0.25, 0.35, 0.25, 0.15))
  lapply(kinds, function(kind) {
    s <- switch(kind,
      seventeen = seventeen(),
      halfway = halfway(),
      random = random_decimal(),
      hex = hex()
    )
    if (stats::runif(1L) < 0.1) s <- paste0(sample(c("-", "+"), 1L), s)
    charToRaw(s)
  })
}

# How the summary shows an input: the string, cut to 60 characters.
describe <- function(bytes) {
  s <- rawToChar(bytes[bytes != as.raw(0)])
  if (nchar(s) > 60L) sprintf("%s... (%d chars)", substr(s, 1L, 57L), nchar(s)) else s
}
