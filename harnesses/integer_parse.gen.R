# Inputs for integer_parse: ASCII strings (see harnesses/integer_parse.R).
#
# Most are numbers: integers, fractions just below and above whole
# numbers, scientific notation that lands on or near an integer, hex with
# and without a fraction and a binary exponent, all crowded near +-2^31;
# then the special values in mixed case. Each may get white space around
# it, a sign and leading zeros, and some are broken: a stray character,
# a second point, an exponent with no digits, a bare "0x".

white <- c(" ", "\t", "\n", "\v", "\f", "\r")

near_limit <- function() {
  sample(c(1, -1), 1L) * (2^31 + sample(-3:2, 1L))
}

some_integer <- function() {
  switch(sample.int(4L, 1L),
    sample(0:1000, 1L),
    near_limit(),
    sample(c(1, -1), 1L) * floor(stats::runif(1L) * 2^31),
    sample(c(1, -1), 1L) * floor(stats::runif(1L) * 2^40)
  )
}

digits_of <- function(v) formatC(abs(v), format = "f", digits = 0L)
sign_of <- function(v) if (v < 0) "-" else sample(c("", "+"), 1L, prob = c(0.8, 0.2))

decimal_string <- function() {
  v <- some_integer()
  frac <- switch(sample.int(5L, 1L),
    "",
    paste0(".", paste(sample(0:9, sample.int(6L, 1L), replace = TRUE), collapse = "")),
    paste0(".", strrep("9", sample(10:25, 1L))),
    paste0(".", strrep("0", sample(10:25, 1L)), "1"),
    "."
  )
  paste0(sign_of(v), digits_of(v), frac)
}

scientific_string <- function() {
  v <- some_integer()
  d <- digits_of(v)
  k <- sample(0:(nchar(d) + 2L), 1L)
  # v = m * 10^k, written with the point moved k places, sometimes off
  # by one in the last digit.
  m <- if (k >= nchar(d)) paste0("0.", strrep("0", k - nchar(d)), d) else {
    paste0(substr(d, 1L, nchar(d) - k), if (k > 0L) ".", if (k > 0L) substr(d, nchar(d) - k + 1L, nchar(d)))
  }
  e <- sample(c("e", "E"), 1L)
  exp_sign <- if (k == 0L) sample(c("", "+", "-"), 1L) else "+"
  paste0(sign_of(v), m, e, exp_sign, k)
}

hex_string <- function() {
  v <- abs(some_integer())
  digits <- character()
  u <- v
  while (u > 0) {
    digits <- c(c(0:9, letters[1:6])[[u %% 16 + 1]], digits)
    u <- u %/% 16
  }
  body <- if (length(digits)) paste(digits, collapse = "") else "0"
  if (stats::runif(1L) < 0.3) body <- toupper(body)
  tail <- switch(sample.int(5L, 1L),
    "",
    paste0(".", paste(sample(c(0:9, letters[1:6]), sample.int(8L, 1L), replace = TRUE), collapse = "")),
    paste0("p", sample(c("", "+", "-"), 1L), sample(0:8, 1L)),
    paste0(".", strrep("f", sample(4:20, 1L))),
    paste0(".8p", sample(c("", "-"), 1L), sample(0:4, 1L))
  )
  paste0(sign_of(sample(c(1, -1), 1L)), sample(c("0x", "0X"), 1L), body, tail)
}

special_string <- function() {
  word <- sample(c("NaN", "nan", "NAN", "Inf", "inf", "INF", "infinity", "Infinity", "INFINITY", "NA", "na", "infinit", "nann"), 1L)
  paste0(sample(c("", "-", "+"), 1L, prob = c(0.6, 0.3, 0.1)), word)
}

pad <- function(s) {
  if (stats::runif(1L) < 0.25) {
    s <- paste0(paste(sample(white, sample.int(3L, 1L), replace = TRUE), collapse = ""), s)
  }
  if (stats::runif(1L) < 0.25) {
    s <- paste0(s, paste(sample(white, sample.int(3L, 1L), replace = TRUE), collapse = ""))
  }
  s
}

broken <- function(s) {
  junk <- sample(strsplit(rawToChar(as.raw(32:126)), "")[[1L]], 1L)
  switch(sample.int(7L, 1L),
    paste0(s, junk),
    paste0(junk, s),
    paste0(s, "."),
    paste0(s, sample(c("e", "E", "e+", "e-", "p", "p-", "L", "i"), 1L)),
    sample(c("", " ", ".", "-", "+", "0x", "0x ", "0x.", "0xp1", "0x.p1", "0x1.8.8", "1.2.3", "+-1", "1e", "e5", "1 2"), 1L),
    paste0(sample(c("0x", "0X"), 1L), sample(c(".", "", " ", "p0", ".p0", "g"), 1L), s),
    sub("^([^.]*[0-9])", "\\1.", s)
  )
}

generate <- function(n) {
  lapply(seq_len(n), function(i) {
    s <- switch(sample.int(4L, 1L, prob = c(0.4, 0.2, 0.25, 0.15)),
      decimal_string(), scientific_string(), hex_string(), special_string()
    )
    if (stats::runif(1L) < 0.2) s <- broken(s)
    if (stats::runif(1L) < 0.1) s <- paste0(substr(s, 1L, 1L), strrep("0", sample.int(10L, 1L)), substring(s, 2L))
    charToRaw(pad(s))
  })
}

describe <- function(bytes) {
  if (any(bytes == as.raw(0L)) || any(as.integer(bytes) > 0x7fL)) {
    return(paste0("0x", paste(format(bytes), collapse = "")))
  }
  encodeString(rawToChar(bytes), quote = "\"")
}
