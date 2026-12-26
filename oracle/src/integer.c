/* The C runtime's integer conversions, for the Stage 5 harnesses:
 * strtol() as strtoi() calls it, and snprintf() with one %d, %i, %o,
 * %x or %X conversion. */
#include <errno.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <R.h>
#include <Rinternals.h>

/* strtol() on each string in the given base. NA when no digit is
 * converted, when the string is not consumed to its end, or when errno
 * is set (overflow, or an invalid base); otherwise the long, which is
 * exact in a double for every value of 32-bit range. */
SEXP oracle_strtol(SEXP x, SEXP base) {
  int b = asInteger(base);
  R_xlen_t n = XLENGTH(x);
  SEXP out = PROTECT(allocVector(REALSXP, n));
  double *po = REAL(out);
  for (R_xlen_t i = 0; i < n; i++) {
    SEXP s = STRING_ELT(x, i);
    if (s == NA_STRING) {
      po[i] = NA_REAL;
      continue;
    }
    const char *p = CHAR(s);
    char *end = NULL;
    errno = 0;
    long v = strtol(p, &end, b);
    po[i] = (errno || end == p || *end != '\0') ? NA_REAL : (double) v;
  }
  UNPROTECT(1);
  return out;
}

/* fmt has been checked in R to hold exactly one integer conversion and
 * nothing else. %d and %i take an int, %o, %x and %X an unsigned int,
 * which is the int's two's-complement bits. NA_integer_ gives NA. */
SEXP oracle_snprintf_int(SEXP fmt, SEXP x) {
  const char *f = CHAR(STRING_ELT(fmt, 0));
  char conv = f[strlen(f) - 1];
  int is_signed = conv == 'd' || conv == 'i';
  R_xlen_t n = XLENGTH(x);
  SEXP out = PROTECT(allocVector(STRSXP, n));
  const int *px = INTEGER(x);
  for (R_xlen_t i = 0; i < n; i++) {
    if (px[i] == NA_INTEGER) {
      SET_STRING_ELT(out, i, NA_STRING);
      continue;
    }
    unsigned int u = (unsigned int) px[i];
    int len = is_signed ? snprintf(NULL, 0, f, px[i]) : snprintf(NULL, 0, f, u);
    if (len < 0) {
      error("snprintf failed for element %lld", (long long) i + 1);
    }
    char *buf = R_alloc((size_t) len + 1, 1);
    if (is_signed) {
      snprintf(buf, (size_t) len + 1, f, px[i]);
    } else {
      snprintf(buf, (size_t) len + 1, f, u);
    }
    SET_STRING_ELT(out, i, mkChar(buf));
  }
  UNPROTECT(1);
  return out;
}
