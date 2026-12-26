# Inputs for utf8_decode, and for utf8_iconv, which sources this file:
# arbitrary bytes, built from pieces so that every class of the
# fingerprints turns up often.
#
# Uniform random bytes are almost never valid past one character, and
# almost never hit the narrow edges of Table 3-7 (E0 A0, ED 9F, F0 90,
# F4 8F). So most inputs are a few pieces, each one well-formed or
# ill-formed in one chosen way; the rest are uniform random bytes.

rand_byte <- function(lo, hi, n = 1L) as.raw(sample(lo:hi, n, replace = TRUE))
cont <- function(n = 1L) rand_byte(0x80, 0xBF, n)
enc <- function(cp) oracle::utf_encode(cp)[[1L]]

# Code points at the edges of the rows of Table 3-7, of Latin-1 and of
# the noncharacter ranges.
edges <- c(
  0x01, 0x7F, 0x80, 0x9F, 0xA0, 0xFF, 0x100, 0x7FF, 0x800, 0xFFF, 0x1000,
  0xCFFF, 0xD000, 0xD7FF, 0xE000, 0xFDCF, 0xFDD0, 0xFDEF, 0xFDF0, 0xFEFF,
  0xFFFD, 0xFFFE, 0xFFFF, 0x10000, 0x1FFFE, 0x3FFFF, 0x40000, 0xFFFFF,
  0x100000, 0x10FFFD, 0x10FFFF
)

piece <- function(kind) {
  switch(kind,
    ascii = rand_byte(0x01, 0x7F, sample.int(4L, 1L)),
    two = enc(sample(0x80:0x7FF, 1L)),
    three = enc(sample(c(0x800:0xD7FF, 0xE000:0xFFFF), 1L)),
    four = enc(sample(0x10000:0x10FFFF, 1L)),
    latin1 = enc(sample(0x80:0xFF, 1L)),
    edge = enc(sample(edges, 1L)),
    bom = as.raw(c(0xEF, 0xBB, 0xBF)),
    surrogate = c(as.raw(0xED), rand_byte(0xA0, 0xBF), cont()),
    overlong = switch(sample.int(3L, 1L),
      c(rand_byte(0xC0, 0xC1), cont()),
      c(as.raw(0xE0), rand_byte(0x80, 0x9F), cont()),
      c(as.raw(0xF0), rand_byte(0x80, 0x8F), cont(2L))
    ),
    beyond = switch(sample.int(3L, 1L),
      c(as.raw(0xF4), rand_byte(0x90, 0xBF), cont(2L)),
      c(rand_byte(0xF5, 0xF7), cont(3L)),
      c(rand_byte(0xF8, 0xFF), cont(sample(0:5, 1L)))
    ),
    truncated = {
      b <- enc(sample(c(0x80:0x7FF, 0x800:0xD7FF, 0xE000:0x10FFFF), 1L))
      b[seq_len(sample.int(length(b) - 1L, 1L))]
    },
    stray = cont(sample.int(3L, 1L)),
    nul = as.raw(0L),
    byte = rand_byte(0x00, 0xFF)
  )
}

kinds <- c(
  "ascii", "two", "three", "four", "latin1", "edge", "bom", "surrogate",
  "overlong", "beyond", "truncated", "stray", "nul", "byte"
)
weights <- c(4, 2, 2, 2, 2, 3, 0.5, 1, 1, 1, 1, 1, 0.3, 1)

generate <- function(n) {
  lapply(seq_len(n), function(i) {
    r <- stats::runif(1L)
    if (r < 0.1) {
      return(rand_byte(0x00, 0xFF, sample.int(16L, 1L)))
    }
    # A third of the rest is well-formed only, so that valid inputs are
    # common enough for the checks that need them.
    pool <- if (r < 0.4) c("ascii", "two", "three", "four", "latin1", "edge", "bom") else kinds
    w <- weights[match(pool, kinds)]
    k <- sample(pool, sample.int(6L, 1L), replace = TRUE, prob = w)
    unlist(lapply(k, piece))
  })
}

# How the summary shows an input: its bytes and its class.
describe <- function(bytes) {
  sprintf("0x%s (%s)", paste(format(bytes), collapse = ""), oracle::utf8_class(bytes))
}
