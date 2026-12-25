/* A strict UTF-8 decoder and a UTF-8/16/32 encoder, written from the
 * Unicode Standard rather than taken from R, so that the text-encoding
 * harnesses compare R with an independent implementation.
 *
 * Decoding follows Unicode 16.0, section 3.9.3, Table 3-7 (well-formed
 * UTF-8 byte sequences):
 *
 *   U+0000..U+007F     00..7F
 *   U+0080..U+07FF     C2..DF  80..BF
 *   U+0800..U+0FFF     E0      A0..BF  80..BF
 *   U+1000..U+CFFF     E1..EC  80..BF  80..BF
 *   U+D000..U+D7FF     ED      80..9F  80..BF
 *   U+E000..U+FFFF     EE..EF  80..BF  80..BF
 *   U+10000..U+3FFFF   F0      90..BF  80..BF  80..BF
 *   U+40000..U+FFFFF   F1..F3  80..BF  80..BF  80..BF
 *   U+100000..U+10FFFF F4      80..8F  80..BF  80..BF
 *
 * An ill-formed stretch is cut into maximal subparts (section 3.9.6,
 * D93b): the longest prefix of a well-formed sequence, or one byte. Each
 * maximal subpart is one unit of the result, as one U+FFFD would be, and
 * carries the reason it is ill-formed. */
#include <R.h>
#include <Rinternals.h>

/* The reasons, in the order R's oracle::utf8_scan() names them. */
enum {
  U8_OK = 0,
  U8_STRAY = 1,     /* 80..BF where a sequence must start */
  U8_OVERLONG = 2,  /* C0, C1; E0 80..9F; F0 80..8F */
  U8_SURROGATE = 3, /* ED A0..BF: U+D800..U+DFFF */
  U8_BEYOND = 4,    /* F4 90..BF; F5..FF: past U+10FFFF */
  U8_TRUNCATED = 5  /* a well-formed prefix cut short */
};

/* Decodes the unit at s[0..n). Returns its length in bytes, at least 1:
 * the whole sequence when it is well-formed, else the maximal subpart. */
static int decode_unit(const unsigned char *s, R_xlen_t n, int *cp, int *why) {
  unsigned c = s[0];
  unsigned lo = 0x80, hi = 0xBF, v;
  int need;
  *cp = NA_INTEGER;
  if (c < 0x80) {
    *cp = (int) c;
    *why = U8_OK;
    return 1;
  }
  if (c < 0xC0) {
    *why = U8_STRAY;
    return 1;
  }
  if (c < 0xC2) {
    *why = U8_OVERLONG;
    return 1;
  }
  if (c < 0xE0) {
    need = 1;
    v = c & 0x1F;
  } else if (c < 0xF0) {
    need = 2;
    v = c & 0x0F;
    if (c == 0xE0) lo = 0xA0;
    if (c == 0xED) hi = 0x9F;
  } else if (c < 0xF5) {
    need = 3;
    v = c & 0x07;
    if (c == 0xF0) lo = 0x90;
    if (c == 0xF4) hi = 0x8F;
  } else {
    *why = U8_BEYOND;
    return 1;
  }
  for (int k = 1; k <= need; k++) {
    if (k >= n) {
      *why = U8_TRUNCATED;
      return k;
    }
    unsigned b = s[k];
    unsigned l = k == 1 ? lo : 0x80, h = k == 1 ? hi : 0xBF;
    if (b < l || b > h) {
      if (k == 1 && b >= 0x80 && b <= 0xBF) {
        /* A continuation byte, but outside the narrowed second-byte
         * range of E0, ED, F0 or F4. */
        *why = (c == 0xE0 || c == 0xF0) ? U8_OVERLONG
             : c == 0xED ? U8_SURROGATE : U8_BEYOND;
      } else {
        *why = U8_TRUNCATED;
      }
      return k;
    }
    v = (v << 6) | (b & 0x3F);
  }
  *cp = (int) v;
  *why = U8_OK;
  return need + 1;
}

/* list(start, length, cp, why): one element per unit. start is 1-based;
 * cp is NA for an ill-formed unit. */
SEXP oracle_utf8_scan(SEXP x) {
  if (TYPEOF(x) != RAWSXP) error("`x` must be a raw vector");
  const unsigned char *s = RAW(x);
  R_xlen_t n = XLENGTH(x), units = 0;
  for (R_xlen_t i = 0; i < n; units++) {
    int cp, why;
    i += decode_unit(s + i, n - i, &cp, &why);
  }
  SEXP start = PROTECT(allocVector(INTSXP, units));
  SEXP len = PROTECT(allocVector(INTSXP, units));
  SEXP cps = PROTECT(allocVector(INTSXP, units));
  SEXP whys = PROTECT(allocVector(INTSXP, units));
  R_xlen_t u = 0;
  for (R_xlen_t i = 0; i < n; u++) {
    int cp, why;
    int k = decode_unit(s + i, n - i, &cp, &why);
    INTEGER(start)[u] = (int) i + 1;
    INTEGER(len)[u] = k;
    INTEGER(cps)[u] = cp;
    INTEGER(whys)[u] = why;
    i += k;
  }
  SEXP out = PROTECT(allocVector(VECSXP, 4));
  SET_VECTOR_ELT(out, 0, start);
  SET_VECTOR_ELT(out, 1, len);
  SET_VECTOR_ELT(out, 2, cps);
  SET_VECTOR_ELT(out, 3, whys);
  SEXP names = PROTECT(allocVector(STRSXP, 4));
  SET_STRING_ELT(names, 0, mkChar("start"));
  SET_STRING_ELT(names, 1, mkChar("length"));
  SET_STRING_ELT(names, 2, mkChar("cp"));
  SET_STRING_ELT(names, 3, mkChar("why"));
  setAttrib(out, R_NamesSymbol, names);
  UNPROTECT(6);
  return out;
}

/* A Unicode scalar value: a code point that is not a surrogate. */
static int is_scalar(int cp) {
  return cp != NA_INTEGER && cp >= 0 && cp <= 0x10FFFF &&
    !(cp >= 0xD800 && cp <= 0xDFFF);
}

/* Unicode 16.0, Table 3-6 (UTF-8 bit distribution). */
static int put_utf8(int cp, unsigned char *o) {
  if (cp < 0x80) {
    o[0] = (unsigned char) cp;
    return 1;
  }
  if (cp < 0x800) {
    o[0] = (unsigned char) (0xC0 | (cp >> 6));
    o[1] = (unsigned char) (0x80 | (cp & 0x3F));
    return 2;
  }
  if (cp < 0x10000) {
    o[0] = (unsigned char) (0xE0 | (cp >> 12));
    o[1] = (unsigned char) (0x80 | ((cp >> 6) & 0x3F));
    o[2] = (unsigned char) (0x80 | (cp & 0x3F));
    return 3;
  }
  o[0] = (unsigned char) (0xF0 | (cp >> 18));
  o[1] = (unsigned char) (0x80 | ((cp >> 12) & 0x3F));
  o[2] = (unsigned char) (0x80 | ((cp >> 6) & 0x3F));
  o[3] = (unsigned char) (0x80 | (cp & 0x3F));
  return 4;
}

static void put_le(unsigned v, int bytes, unsigned char *o) {
  for (int k = 0; k < bytes; k++) o[k] = (unsigned char) ((v >> (8 * k)) & 0xFF);
}

/* Unicode 16.0, Table 3-5 (UTF-16 bit distribution), little-endian. */
static int put_utf16le(int cp, unsigned char *o) {
  if (cp < 0x10000) {
    put_le((unsigned) cp, 2, o);
    return 2;
  }
  unsigned v = (unsigned) cp - 0x10000;
  put_le(0xD800 | (v >> 10), 2, o);
  put_le(0xDC00 | (v & 0x3FF), 2, o + 2);
  return 4;
}

/* One raw vector per code point, or NULL where it is not a Unicode
 * scalar value (NA, negative, a surrogate, past U+10FFFF). form is 8, 16
 * (UTF-16LE) or 32 (UTF-32LE). */
SEXP oracle_utf_encode(SEXP x, SEXP form) {
  if (TYPEOF(x) != INTSXP) error("`x` must be an integer vector");
  int f = asInteger(form);
  if (f != 8 && f != 16 && f != 32) error("`form` must be 8, 16 or 32");
  R_xlen_t n = XLENGTH(x);
  SEXP out = PROTECT(allocVector(VECSXP, n));
  for (R_xlen_t i = 0; i < n; i++) {
    int cp = INTEGER(x)[i];
    if (!is_scalar(cp)) continue;
    unsigned char buf[4];
    int k = f == 8 ? put_utf8(cp, buf) : f == 16 ? put_utf16le(cp, buf) : 4;
    if (f == 32) put_le((unsigned) cp, 4, buf);
    SEXP r = allocVector(RAWSXP, k);
    SET_VECTOR_ELT(out, i, r);
    for (int j = 0; j < k; j++) RAW(r)[j] = buf[j];
  }
  UNPROTECT(1);
  return out;
}
