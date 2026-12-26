# Checks the UTF-8 decoder and the encoders against published vectors
# before any harness relies on them. Nothing here comes from R's own
# UTF-8 code: the expected values are transcribed from the sources below.
#
# Sources:
# - The Unicode Standard, Version 16.0, Core Specification, chapter 3
#   (https://www.unicode.org/versions/Unicode16.0.0/core-spec/chapter-3/):
#   Table 3-4 (examples of the encoding forms), Table 3-7 (well-formed
#   UTF-8 byte sequences, with the examples in the text after it) and
#   Tables 3-8 to 3-11 (U+FFFD substitution of maximal subparts).
#   Unicode Terms of Use: https://www.unicode.org/copyright.html.
# - Markus Kuhn, "UTF-8 decoder capability and stress test", 2015-08-28,
#   https://www.cl.cam.ac.uk/~mgk25/ucs/examples/UTF-8-test.txt
#   (SHA-256 b51cfe9a8d2689c90b10a13a3624092d546e0837c6ff835b6e5d713c5749c8c6),
#   licensed CC BY 4.0. Its section numbers label the cases below. It does
#   not prescribe how many U+FFFD a decoder gives, so only its validity
#   and its code points are used, except where a count is derived from
#   Unicode's maximal subparts and says so. Its 5- and 6-byte forms, and
#   4-byte forms past U+10FFFF, are ill-formed since RFC 3629 (2003).
library(oracle)

check <- function(ok, what) if (!isTRUE(ok)) stop("oracle UTF-8 self-test failed: ", what)
hex <- function(s) as.raw(strtoi(strsplit(s, " ", fixed = TRUE)[[1L]], 16L))
cat_hex <- function(...) unlist(lapply(c(...), hex))
FFFD <- -1L # an ill-formed unit, as one U+FFFD

# The units as code points, with FFFD for each ill-formed one.
units <- function(bytes) {
  cp <- utf8_scan(bytes)$cp
  cp[is.na(cp)] <- FFFD
  cp
}

valid <- function(case, s, cp) {
  b <- hex(s)
  check(utf8_valid(b), paste(case, "is valid"))
  check(identical(utf8_codepoints(b), as.integer(cp)), paste(case, "code points"))
  check(identical(utf_encode_string(cp), b), paste(case, "encodes back"))
}
invalid <- function(case, bytes) {
  if (is.character(bytes)) bytes <- hex(bytes)
  check(!utf8_valid(bytes), paste(case, "is ill-formed"))
  check(is.null(utf8_codepoints(bytes)), paste(case, "has no code points"))
}

# --- Unicode 16.0, Table 3-4 --------------------------------------------

forms <- list(
  list(0x004D, "4D", "4D 00", "4D 00 00 00"),
  list(0x0430, "D0 B0", "30 04", "30 04 00 00"),
  list(0x4E8C, "E4 BA 8C", "8C 4E", "8C 4E 00 00"),
  list(0x10302, "F0 90 8C 82", "00 D8 02 DF", "02 03 01 00")
)
for (f in forms) {
  what <- sprintf("Table 3-4 U+%04X", f[[1]])
  check(identical(utf_encode(f[[1]], "UTF-8")[[1]], hex(f[[2]])), paste(what, "UTF-8"))
  check(identical(utf_encode(f[[1]], "UTF-16LE")[[1]], hex(f[[3]])), paste(what, "UTF-16LE"))
  check(identical(utf_encode(f[[1]], "UTF-32LE")[[1]], hex(f[[4]])), paste(what, "UTF-32LE"))
  valid(what, f[[2]], f[[1]])
}

# --- Unicode 16.0, Table 3-7 and the text after it ----------------------

invalid("Table 3-7 text: E0 9F 80", "E0 9F 80")
valid("Table 3-7 text: F4 80 83 92", "F4 80 83 92", 0x1000D2)

# Table 3-7 restated as byte ranges, independently of utf8.c, and
# compared with the decoder on every 1- and 2-byte string and on the
# 3- and 4-byte strings around each range boundary.
rows <- list(
  list(0x00:0x7F),
  list(0xC2:0xDF, 0x80:0xBF),
  list(0xE0, 0xA0:0xBF, 0x80:0xBF),
  list(0xE1:0xEC, 0x80:0xBF, 0x80:0xBF),
  list(0xED, 0x80:0x9F, 0x80:0xBF),
  list(0xEE:0xEF, 0x80:0xBF, 0x80:0xBF),
  list(0xF0, 0x90:0xBF, 0x80:0xBF, 0x80:0xBF),
  list(0xF1:0xF3, 0x80:0xBF, 0x80:0xBF, 0x80:0xBF),
  list(0xF4, 0x80:0x8F, 0x80:0xBF, 0x80:0xBF)
)
one_row <- function(b) {
  any(vapply(rows, function(r) {
    length(r) == length(b) && all(mapply(function(x, range) x %in% range, b, r))
  }, NA))
}
# Well-formed: empty, or a row followed by a well-formed rest.
table_3_7 <- function(b) {
  b <- as.integer(b)
  if (!length(b)) {
    return(TRUE)
  }
  for (k in seq_len(min(4L, length(b)))) {
    if (one_row(b[seq_len(k)]) && table_3_7(b[-seq_len(k)])) {
      return(TRUE)
    }
  }
  FALSE
}
edges <- c(0x00, 0x7F, 0x80, 0x8F, 0x90, 0x9F, 0xA0, 0xBF, 0xC0)
strings <- c(
  lapply(0:255, as.raw),
  lapply(0:65535, function(i) as.raw(c(i %/% 256L, i %% 256L))),
  apply(expand.grid(0xE0:0xEF, 0x7F:0xC0, edges), 1, as.raw, simplify = FALSE),
  apply(expand.grid(0xF0:0xF5, 0x7F:0xC0, edges, edges), 1, as.raw, simplify = FALSE)
)
for (b in strings) {
  check(identical(utf8_valid(b), table_3_7(b)), paste("Table 3-7 on", paste(format(b), collapse = " ")))
}

# --- Unicode 16.0, Tables 3-8 to 3-11: maximal subparts ------------------

check(identical(units(hex("C0 AF E0 80 BF F0 81 82 41")), c(rep(FFFD, 8), 0x41L)), "Table 3-8")
check(identical(units(hex("ED A0 80 ED BF BF ED AF 41")), c(rep(FFFD, 8), 0x41L)), "Table 3-9")
check(identical(
  units(hex("F4 91 92 93 FF 41 80 BF 42")),
  c(rep(FFFD, 5), 0x41L, FFFD, FFFD, 0x42L)
), "Table 3-10")
check(identical(units(hex("E1 80 E2 F0 91 92 F1 BF 41")), c(rep(FFFD, 4), 0x41L)), "Table 3-11")

# The reasons behind those tables.
check(identical(utf8_scan(hex("C0 AF E0 80"))$why, c("overlong", "stray continuation byte", "overlong", "stray continuation byte")), "reasons, Table 3-8")
check(identical(utf8_scan(hex("ED A0 80"))$why, c("surrogate", "stray continuation byte", "stray continuation byte")), "reasons, Table 3-9")
check(identical(utf8_scan(hex("F4 91 FF"))$why, c("> U+10FFFF", "stray continuation byte", "> U+10FFFF")), "reasons, Table 3-10")
check(identical(utf8_scan(hex("E1 80 E2 F0 91 92"))$why, rep("truncated sequence", 3)), "reasons, Table 3-11")
check(identical(utf8_scan(hex("E1 80 E2 F0 91 92"))$length, c(2L, 1L, 3L)), "subpart lengths, Table 3-11")

# --- Markus Kuhn's stress test -------------------------------------------

valid("Kuhn 1", "CE BA E1 BD B9 CF 83 CE BC CE B5", c(0x03BA, 0x1F79, 0x03C3, 0x03BC, 0x03B5))
valid("Kuhn 2.1.1", "00", 0x0000)
valid("Kuhn 2.1.2", "C2 80", 0x0080)
valid("Kuhn 2.1.3", "E0 A0 80", 0x0800)
valid("Kuhn 2.1.4", "F0 90 80 80", 0x10000)
invalid("Kuhn 2.1.5", "F8 88 80 80 80")
invalid("Kuhn 2.1.6", "FC 84 80 80 80 80")
valid("Kuhn 2.2.1", "7F", 0x007F)
valid("Kuhn 2.2.2", "DF BF", 0x07FF)
valid("Kuhn 2.2.3", "EF BF BF", 0xFFFF)
invalid("Kuhn 2.2.4", "F7 BF BF BF")
invalid("Kuhn 2.2.5", "FB BF BF BF BF")
invalid("Kuhn 2.2.6", "FD BF BF BF BF BF")
valid("Kuhn 2.3.1", "ED 9F BF", 0xD7FF)
valid("Kuhn 2.3.2", "EE 80 80", 0xE000)
valid("Kuhn 2.3.3", "EF BF BD", 0xFFFD)
valid("Kuhn 2.3.4", "F4 8F BF BF", 0x10FFFF)
invalid("Kuhn 2.3.5", "F4 90 80 80")

# 3.1: unexpected continuation bytes, each its own unit.
for (k in 1:7) invalid(paste0("Kuhn 3.1.", k), rep_len(as.raw(c(0x80, 0xBF)), k))
check(identical(units(as.raw(0x80:0xBF)), rep(FFFD, 64L)), "Kuhn 3.1.9")
# 3.2: every lead byte followed by a space: the lead is one unit and the
# space decodes.
for (lead in 0xC0:0xFD) {
  case <- sprintf("Kuhn 3.2, %02X then space", lead)
  b <- as.raw(c(lead, 0x20))
  invalid(case, b)
  check(identical(units(b), c(FFFD, 0x20L)), case)
}
# 3.3: last byte missing.
kuhn_3_3 <- c(
  "C0", "E0 80", "F0 80 80", "F8 80 80 80", "FC 80 80 80 80",
  "DF", "EF BF", "F7 BF BF", "FB BF BF BF", "FD BF BF BF BF"
)
for (k in seq_along(kuhn_3_3)) invalid(paste0("Kuhn 3.3.", k), kuhn_3_3[[k]])
# 3.4: their concatenation. 29 maximal subparts: only DF and EF BF are
# prefixes of well-formed sequences; every other byte is its own unit.
b <- cat_hex(kuhn_3_3)
invalid("Kuhn 3.4", b)
check(identical(units(b), rep(FFFD, 29L)), "Kuhn 3.4: 29 maximal subparts")
invalid("Kuhn 3.5.1", "FE")
invalid("Kuhn 3.5.2", "FF")
invalid("Kuhn 3.5.3", "FE FE FF FF")
# 4: overlong forms.
kuhn_4 <- list(
  "4.1.1" = "C0 AF", "4.1.2" = "E0 80 AF", "4.1.3" = "F0 80 80 AF",
  "4.1.4" = "F8 80 80 80 AF", "4.1.5" = "FC 80 80 80 80 AF",
  "4.2.1" = "C1 BF", "4.2.2" = "E0 9F BF", "4.2.3" = "F0 8F BF BF",
  "4.2.4" = "F8 87 BF BF BF", "4.2.5" = "FC 83 BF BF BF BF",
  "4.3.1" = "C0 80", "4.3.2" = "E0 80 80", "4.3.3" = "F0 80 80 80",
  "4.3.4" = "F8 80 80 80 80", "4.3.5" = "FC 80 80 80 80 80"
)
for (case in names(kuhn_4)) invalid(paste("Kuhn", case), kuhn_4[[case]])
for (case in c("4.1.1", "4.1.2", "4.1.3", "4.2.1", "4.2.2", "4.2.3", "4.3.1", "4.3.2", "4.3.3")) {
  check(utf8_scan(hex(kuhn_4[[case]]))$why[[1L]] == "overlong", paste("Kuhn", case, "is overlong"))
}
# 5.1 and 5.2: surrogates, single and paired.
kuhn_5_1 <- c("ED A0 80", "ED AD BF", "ED AE 80", "ED AF BF", "ED B0 80", "ED BE 80", "ED BF BF")
for (k in seq_along(kuhn_5_1)) {
  invalid(paste0("Kuhn 5.1.", k), kuhn_5_1[[k]])
  check(utf8_class(hex(kuhn_5_1[[k]])) == "surrogate", paste0("Kuhn 5.1.", k, " class"))
}
pairs <- expand.grid(high = kuhn_5_1[1:4], low = kuhn_5_1[c(5, 7)], stringsAsFactors = FALSE)
for (k in seq_len(nrow(pairs))) invalid(paste0("Kuhn 5.2.", k), cat_hex(pairs$high[[k]], pairs$low[[k]]))
# 5.3: noncharacters are valid (Corrigendum #9).
valid("Kuhn 5.3.1", "EF BF BE", 0xFFFE)
valid("Kuhn 5.3.2", "EF BF BF", 0xFFFF)
valid("Kuhn 5.3.3", paste(sprintf("EF B7 %02X", 0x90:0xAF), collapse = " "), 0xFDD0:0xFDEF)
kuhn_5_3_4 <- paste(
  "F0 9F BF BE F0 9F BF BF F0 AF BF BE F0 AF BF BF F0 BF BF BE F0 BF BF BF",
  "F1 8F BF BE F1 8F BF BF F1 9F BF BE F1 9F BF BF F1 AF BF BE F1 AF BF BF",
  "F1 BF BF BE F1 BF BF BF F2 8F BF BE F2 8F BF BF F2 9F BF BE F2 9F BF BF",
  "F2 AF BF BE F2 AF BF BF F2 BF BF BE F2 BF BF BF F3 8F BF BE F3 8F BF BF",
  "F3 9F BF BE F3 9F BF BF F3 AF BF BE F3 AF BF BF F3 BF BF BE F3 BF BF BF",
  "F4 8F BF BE F4 8F BF BF"
)
valid("Kuhn 5.3.4", kuhn_5_3_4, as.vector(rbind(1:16 * 0x10000 + 0xFFFE, 1:16 * 0x10000 + 0xFFFF)))
check(utf8_class(hex(kuhn_5_3_4)) == "noncharacter", "Kuhn 5.3.4 class")

# --- Encoder edges and a full round trip ---------------------------------

not_scalars <- c(NA, -1L, 0xD800L, 0xDBFFL, 0xDC00L, 0xDFFFL, 0x110000L, .Machine$integer.max)
for (form in c("UTF-8", "UTF-16LE", "UTF-32LE")) {
  check(all(vapply(utf_encode(not_scalars, form), is.null, NA)), paste("no", form, "for non-scalars"))
}
check(identical(utf_encode(0x10FFFF, "UTF-16LE")[[1]], hex("FF DB FF DF")), "UTF-16LE of U+10FFFF")
check(identical(utf_encode(0xFFFF, "UTF-16LE")[[1]], hex("FF FF")), "UTF-16LE of U+FFFF")
scalars <- c(0:0xD7FF, 0xE000:0x10FFFF)
check(identical(utf8_codepoints(unlist(utf_encode(scalars))), scalars), "every scalar value round trips")

# --- Classes -------------------------------------------------------------

classes <- list(
  "empty" = raw(), "ASCII" = "41", "valid 2-byte" = "41 C3 A9", "valid 3-byte" = "E2 82 AC",
  "valid 4-byte" = "F0 9F 98 84", "BOM" = "EF BB BF 41", "noncharacter" = "EF B7 90",
  "embedded NUL" = "41 00 42", "stray continuation byte" = "41 80",
  "truncated sequence" = "E2 82", "overlong" = "C0 AF 80", "surrogate" = "ED A0 80 C0 AF",
  "> U+10FFFF" = "F4 90 80 80 ED A0 80"
)
for (cls in names(classes)) {
  b <- classes[[cls]]
  if (is.character(b)) b <- hex(b)
  check(identical(utf8_class(b), cls), paste("class", cls))
}

cat("oracle UTF-8 self-test passed:", R.version.string, R.version$platform, "\n")
