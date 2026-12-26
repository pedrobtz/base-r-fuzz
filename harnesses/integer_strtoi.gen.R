# Inputs for integer_strtoi: a base byte, then an ASCII string (see
# harnesses/integer_strtoi.R).
#
# Most strings are numbers written in their base, with values crowded
# at the ends of the 32-bit range and past it, and with the decorations
# strtol() allows (blanks, a sign, leading zeros, the 0x prefix, either
# case). Some are then broken: a stray character, a trailing blank, a
# digit too big for the base, a bare prefix. The rest are random ASCII.

# Byte 1: 0 is base 0, 1 to 35 base 2 to 36, 36 the default, 37 base 10.
base_byte <- function() {
  sel <- sample(c(0L, 1L, 7L, 9L, 15L, 35L, 36L, 37L, sample(2:34, 1L)), 1L,
    prob = c(0.15, 0.08, 0.1, 0.1, 0.15, 0.07, 0.1, 0.1, 0.15)
  )
  as.raw(sel)
}

base_of <- function(sel) {
  if (sel == 0L || sel == 36L) 0L else if (sel == 37L) 10L else sel + 1L
}

some_value <- function() {
  switch(sample.int(5L, 1L),
    sample(0:300, 1L),
    2^31 + sample(-3:2, 1L),
    floor(stats::runif(1L) * 2^31),
    floor(stats::runif(1L) * 2^40),
    floor(2^sample(31:51, 1L) * stats::runif(1L, 1, 2))
  )
}

# Past 2^63, where a 64-bit long overflows too: random digits.
long_digits <- function(b) {
  digits <- c(0:9, letters)[seq_len(b)]
  paste(c(sample(digits[-1L], 1L), sample(digits, sample(20:70, 1L), replace = TRUE)), collapse = "")
}

# v >= 0 written in base b, in lower or upper case.
in_base <- function(v, b) {
  digits <- c(0:9, letters)
  if (v == 0) {
    return("0")
  }
  out <- character()
  while (v > 0) {
    out <- c(digits[[v %% b + 1]], out)
    v <- v %/% b
  }
  s <- paste(out, collapse = "")
  if (stats::runif(1L) < 0.3) toupper(s) else s
}

white <- c(" ", "\t", "\n", "\v", "\f", "\r")

number_string <- function(sel) {
  b <- base_of(sel)
  shown <- if (sel == 0L || sel == 36L) sample(c(8L, 10L, 16L), 1L) else b
  body <- if (stats::runif(1L) < 0.1) long_digits(shown) else in_base(some_value(), shown)
  if (shown == 8L && (sel == 0L || sel == 36L) && body != "0") body <- paste0("0", body)
  if (shown == 16L && (b == 0L || stats::runif(1L) < 0.5)) {
    body <- paste0(sample(c("0x", "0X"), 1L), body)
  }
  if (stats::runif(1L) < 0.15) body <- paste0(strrep("0", sample.int(12L, 1L)), body)
  sign <- sample(c("", "-", "+"), 1L, prob = c(0.5, 0.4, 0.1))
  lead <- if (stats::runif(1L) < 0.2) paste(sample(white, sample.int(3L, 1L), replace = TRUE), collapse = "") else ""
  paste0(lead, sign, body)
}

broken <- function(s) {
  ascii <- rawToChar(as.raw(32:126))
  junk <- sample(strsplit(ascii, "")[[1L]], 1L)
  switch(sample.int(7L, 1L),
    paste0(s, junk),
    paste0(s, sample(white, 1L)),
    paste0(junk, s),
    sub("^(.)", paste0("\\1", junk), s),
    sample(c("", "-", "+", " ", "0x", "0X", "-0x", "0x ", "0xg", "0x-1", "+-1", "--1", " - 1"), 1L),
    paste0(s, "L"),
    paste0("0x", s)
  )
}

random_ascii <- function() {
  as.raw(sample(c(9:13, 32:126), sample(0:12, 1L), replace = TRUE))
}

generate <- function(n) {
  lapply(seq_len(n), function(i) {
    b <- base_byte()
    kind <- sample.int(3L, 1L, prob = c(0.55, 0.3, 0.15))
    s <- switch(kind,
      charToRaw(number_string(as.integer(b))),
      charToRaw(broken(number_string(as.integer(b)))),
      random_ascii()
    )
    c(b, s)
  })
}

# How the summary shows an input: the base and the string.
describe <- function(bytes) {
  if (!length(bytes)) {
    return("(empty)")
  }
  sel <- as.integer(bytes[[1L]]) %% 38L
  base <- if (sel == 36L) "default" else base_of(sel)
  s <- bytes[-1L]
  text <- if (any(s == as.raw(0L)) || any(as.integer(s) > 0x7fL)) {
    paste0("0x", paste(format(s), collapse = ""))
  } else {
    encodeString(rawToChar(s), quote = "\"")
  }
  sprintf("base %s, %s", base, text)
}
