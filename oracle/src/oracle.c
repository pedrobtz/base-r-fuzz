/* The C runtime's number conversions, called directly so that R's own
 * formatting (trio on Windows) and parsing (R_strtod) are not involved.
 * The UTF-8 decoder and encoder are in utf8.c, strtol() and integer
 * snprintf() in integer.c. */
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <R.h>
#include <Rinternals.h>
#include <R_ext/Rdynload.h>

/* fmt has been checked in R to hold exactly one floating-point
 * conversion and nothing else, so passing a double is well defined. */
SEXP oracle_snprintf(SEXP fmt, SEXP x) {
  const char *f = CHAR(STRING_ELT(fmt, 0));
  R_xlen_t n = XLENGTH(x);
  SEXP out = PROTECT(allocVector(STRSXP, n));
  const double *px = REAL(x);
  for (R_xlen_t i = 0; i < n; i++) {
    int len = snprintf(NULL, 0, f, px[i]);
    if (len < 0) {
      error("snprintf failed for element %lld", (long long) i + 1);
    }
    char *buf = R_alloc((size_t) len + 1, 1);
    snprintf(buf, (size_t) len + 1, f, px[i]);
    SET_STRING_ELT(out, i, mkChar(buf));
  }
  UNPROTECT(1);
  return out;
}

/* NA when strtod does not consume the whole string, so a partial parse
 * is never mistaken for a value. */
SEXP oracle_strtod(SEXP x) {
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
    double v = strtod(p, &end);
    po[i] = (end == p || *end != '\0') ? NA_REAL : v;
  }
  UNPROTECT(1);
  return out;
}

SEXP oracle_utf8_scan(SEXP x);
SEXP oracle_utf_encode(SEXP x, SEXP form);
SEXP oracle_strtol(SEXP x, SEXP base);
SEXP oracle_snprintf_int(SEXP fmt, SEXP x);
SEXP oracle_model_sum(SEXP x, SEXP narm, SEXP wide);
SEXP oracle_model_prod(SEXP x, SEXP narm, SEXP wide);
SEXP oracle_model_cumsum(SEXP x, SEXP wide);
SEXP oracle_model_mean(SEXP x, SEXP wide);
SEXP oracle_model_var(SEXP x, SEXP wide, SEXP fused);

static const R_CallMethodDef call_methods[] = {
  {"oracle_snprintf", (DL_FUNC) &oracle_snprintf, 2},
  {"oracle_strtod", (DL_FUNC) &oracle_strtod, 1},
  {"oracle_utf8_scan", (DL_FUNC) &oracle_utf8_scan, 1},
  {"oracle_utf_encode", (DL_FUNC) &oracle_utf_encode, 2},
  {"oracle_strtol", (DL_FUNC) &oracle_strtol, 2},
  {"oracle_snprintf_int", (DL_FUNC) &oracle_snprintf_int, 2},
  {"oracle_model_sum", (DL_FUNC) &oracle_model_sum, 3},
  {"oracle_model_prod", (DL_FUNC) &oracle_model_prod, 3},
  {"oracle_model_cumsum", (DL_FUNC) &oracle_model_cumsum, 2},
  {"oracle_model_mean", (DL_FUNC) &oracle_model_mean, 2},
  {"oracle_model_var", (DL_FUNC) &oracle_model_var, 3},
  {NULL, NULL, 0}
};

void R_init_oracle(DllInfo *dll) {
  R_registerRoutines(dll, NULL, call_methods, NULL, NULL);
  R_useDynamicSymbols(dll, FALSE);
}
