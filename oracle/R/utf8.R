# The reasons a unit is ill-formed, in the order of the codes in utf8.c.
utf8_reasons <- c(
  "ok", "stray continuation byte", "overlong", "surrogate", "> U+10FFFF",
  "truncated sequence"
)

# Decode bytes as UTF-8, strictly (Unicode 16.0, Table 3-7)
#
# @param bytes A raw vector.
# @return A list of equal-length vectors, one element per unit: `start`
#   (1-based byte offset), `length` (bytes), `cp` (the code point, `NA`
#   for an ill-formed unit) and `why` (`"ok"` or why the unit is
#   ill-formed). An ill-formed unit is one maximal subpart (Unicode 16.0,
#   section 3.9.6), as one U+FFFD would replace.
utf8_scan <- function(bytes) {
  s <- .Call(oracle_utf8_scan, as.raw(bytes))
  s$why <- utf8_reasons[s$why + 1L]
  s
}

# Is `bytes` well-formed UTF-8?
utf8_valid <- function(bytes) all(utf8_scan(bytes)$why == "ok")

# The code points of well-formed UTF-8, or NULL when it is ill-formed.
utf8_codepoints <- function(bytes) {
  s <- utf8_scan(bytes)
  if (all(s$why == "ok")) s$cp else NULL
}

utf_form <- function(form) {
  switch(form,
    "UTF-8" = 8L,
    "UTF-16LE" = 16L,
    "UTF-32LE" = 32L,
    stop("`form` must be \"UTF-8\", \"UTF-16LE\" or \"UTF-32LE\"")
  )
}

# Encode code points in UTF-8, UTF-16LE or UTF-32LE
#
# @param cp An integer vector.
# @param form `"UTF-8"`, `"UTF-16LE"` or `"UTF-32LE"`.
# @return A list with one raw vector per code point, `NULL` where the
#   code point is not a Unicode scalar value (`NA`, negative, a surrogate
#   U+D800..U+DFFF, or past U+10FFFF).
utf_encode <- function(cp, form = "UTF-8") {
  .Call(oracle_utf_encode, as.integer(cp), utf_form(form))
}

# The whole string: one raw vector, or NULL if any code point is invalid.
utf_encode_string <- function(cp, form = "UTF-8") {
  units <- utf_encode(cp, form)
  if (any(vapply(units, is.null, NA))) NULL else unlist(units) %||% raw()
}

# Noncharacters: U+FDD0..U+FDEF and the last two code points of every
# plane (Unicode 16.0, section 23.7; valid since Corrigendum #9).
is_noncharacter <- function(cp) {
  !is.na(cp) & ((cp >= 0xFDD0 & cp <= 0xFDEF) | bitwAnd(cp, 0xFFFE) == 0xFFFE)
}

# The coarse class of a byte string, for fingerprints
#
# The first ill-formed reason in this order wins, so that a string with
# several kinds of error is counted under the rarer one: past U+10FFFF
# (including the bytes F5..FF), surrogate, overlong, truncated sequence,
# stray continuation byte. Then embedded NUL, then for well-formed text:
# BOM (U+FEFF anywhere), noncharacter, valid 4-, 3- or 2-byte, ASCII,
# empty.
utf8_class <- function(bytes) {
  s <- utf8_scan(bytes)
  for (why in c("> U+10FFFF", "surrogate", "overlong", "truncated sequence", "stray continuation byte")) {
    if (why %in% s$why) {
      return(why)
    }
  }
  if (any(bytes == as.raw(0L))) {
    return("embedded NUL")
  }
  if (!length(s$cp)) {
    return("empty")
  }
  if (any(s$cp == 0xFEFF)) {
    return("BOM")
  }
  if (any(is_noncharacter(s$cp))) {
    return("noncharacter")
  }
  switch(max(s$length), "ASCII", "valid 2-byte", "valid 3-byte", "valid 4-byte")
}
