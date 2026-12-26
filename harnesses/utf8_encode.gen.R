# Inputs for utf8_encode: a vector of 32-bit little-endian integers, the
# code points given to intToUtf8(). The bit pattern 0x80000000 is
# NA_integer_.
#
# Uniform random integers are almost all past U+10FFFF or negative, so
# each element is drawn from a class instead: scalar values (some at the
# edges of the UTF-8 lengths), zero, lone surrogates, surrogate pairs in
# order and reversed, past U+10FFFF, negative and NA.

edges <- c(
  0x01, 0x7F, 0x80, 0xFF, 0x7FF, 0x800, 0xD7FF, 0xE000, 0xFDD0, 0xFEFF,
  0xFFFD, 0xFFFE, 0xFFFF, 0x10000, 0x10FFFF
)

element <- function(kind) {
  switch(kind,
    ascii = sample(0x01:0x7F, 1L),
    scalar = sample(c(0x80:0xD7FF, 0xE000:0x10FFFF), 1L),
    edge = sample(edges, 1L),
    zero = 0L,
    high = sample(0xD800:0xDBFF, 1L),
    low = sample(0xDC00:0xDFFF, 1L),
    pair = c(sample(0xD800:0xDBFF, 1L), sample(0xDC00:0xDFFF, 1L)),
    reversed = c(sample(0xDC00:0xDFFF, 1L), sample(0xD800:0xDBFF, 1L)),
    beyond = sample(c(0x110000L, 0x10FFFFL + sample.int(1e6, 1L), .Machine$integer.max), 1L),
    negative = -sample(c(1L, sample.int(.Machine$integer.max, 1L)), 1L),
    na = NA_integer_
  )
}

kinds <- c("ascii", "scalar", "edge", "zero", "high", "low", "pair", "reversed", "beyond", "negative", "na")
weights <- c(4, 4, 3, 1, 1, 1, 2, 1, 1, 1, 0.5)

generate <- function(n) {
  lapply(seq_len(n), function(i) {
    # A third use only scalar values, so that the valid paths are common.
    pool <- if (stats::runif(1L) < 0.33) kinds[1:3] else kinds
    k <- sample(pool, sample(0:6, 1L), replace = TRUE, prob = weights[match(pool, kinds)])
    cp <- as.integer(unlist(lapply(k, element)))
    writeBin(cp, raw(), size = 4L, endian = "little")
  })
}

describe <- function(bytes) {
  cp <- readBin(bytes, "integer", length(bytes) %/% 4L, size = 4L, endian = "little")
  shown <- ifelse(is.na(cp), "NA", ifelse(cp < 0, as.character(cp), sprintf("0x%X", cp)))
  paste0("c(", paste(shown, collapse = ", "), ")")
}
