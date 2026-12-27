/* The C runtime's number conversions, called directly so that R's own
 * formatting (trio on Windows) and parsing (R_strtod) are not involved.
 * The UTF-8 decoder and encoder are in utf8.c, strtol() and integer
 * snprintf() in integer.c. */
#include <errno.h>
#include <float.h>
#include <math.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <R.h>
#include <Rinternals.h>
#include <R_ext/Rdynload.h>

/* snprintf() of one double. The UCRT rounds an exact decimal tie away
 * from zero unless asked for standard rounding (to even, as C99's Annex
 * F and glibc do), and mingw-w64's snprintf() does not ask. */
#ifdef _UCRT
#ifndef _CRT_INTERNAL_PRINTF_STANDARD_ROUNDING
#define _CRT_INTERNAL_PRINTF_STANDARD_ROUNDING 0x0020ULL
#endif
#endif
static int format_double(char *buf, size_t size, const char *f, ...) {
  va_list ap;
  va_start(ap, f);
#ifdef _UCRT
  int len = __stdio_common_vsprintf(_CRT_INTERNAL_PRINTF_STANDARD_SNPRINTF_BEHAVIOR |
                                        _CRT_INTERNAL_PRINTF_STANDARD_ROUNDING,
                                    buf, size, f, NULL, ap);
#else
  int len = vsnprintf(buf, size, f, ap);
#endif
  va_end(ap);
  return len < 0 ? -1 : len;
}

/* fmt has been checked in R to hold exactly one floating-point
 * conversion and nothing else, so passing a double is well defined. */
SEXP oracle_snprintf(SEXP fmt, SEXP x) {
  const char *f = CHAR(STRING_ELT(fmt, 0));
  R_xlen_t n = XLENGTH(x);
  SEXP out = PROTECT(allocVector(STRSXP, n));
  const double *px = REAL(x);
  for (R_xlen_t i = 0; i < n; i++) {
    int len = format_double(NULL, 0, f, px[i]);
    if (len < 0) {
      error("snprintf failed for element %lld", (long long) i + 1);
    }
    char *buf = R_alloc((size_t) len + 1, 1);
    format_double(buf, (size_t) len + 1, f, px[i]);
    SET_STRING_ELT(out, i, mkChar(buf));
  }
  UNPROTECT(1);
  return out;
}

/* strtod() is never given more than SHORT_DIGITS significant digits.
 * The strtod() of macOS (Apple Libc's strtofp.c, since macOS 13.3) fails
 * an assertion and aborts the process on some longer decimal strings
 * next to a halfway point between two doubles (base-r-fuzz#20), and the
 * UCRT's ignores digits after the 768th. So every decimal is rebuilt as
 * its significant digits and an exponent. One of at most SHORT_DIGITS
 * digits goes to strtod() like that. A longer one lies strictly between
 * two numbers of SHORT_DIGITS - 1 digits; when they convert to different
 * doubles, it is compared exactly with the halfway point between them,
 * from their exact decimal expansions (snprintf "%.766e"), ties to even.
 * This is the method of R patch group 1 (r-patches/group-1-0001-...diff).
 * Hexadecimal, "inf" and "nan" still go to strtod() as they are. */
#define SHORT_DIGITS 26
/* A double has at most 767 significant digits, and a halfway point
 * between two doubles 768: later digits only matter if not all 0. */
#define MAX_SIG_DIGITS 768

typedef long long exp_t; /* long is 32 bits on Windows */

/* d[0..n) * 10^e, for digits d without leading zeros, n <= SHORT_DIGITS */
static double short_strtod(const char *d, int n, exp_t e) {
  char buf[SHORT_DIGITS + 32];
  memcpy(buf, d, (size_t) n);
  snprintf(buf + n, sizeof(buf) - (size_t) n, "e%lld", e);
  return strtod(buf, NULL);
}

/* The digits of x > 0, exactly (767, some trailing zeros), with the
 * exponent of the last in *e */
static int exact_digits(double x, char *d, exp_t *e) {
  char buf[MAX_SIG_DIGITS + 32], *p = buf;
  int n = 0;
  snprintf(buf, sizeof(buf), "%.*e", MAX_SIG_DIGITS - 2, x);
  for (; *p != 'e'; p++) {
    if (*p >= '0' && *p <= '9') d[n++] = *p;
  }
  *e = atoi(p + 1) - (n - 1);
  return n;
}

/* s = x * 10^ex + y * 10^ey, for nx digits x and ny digits y without
 * leading zeros. Returns the number of digits of s, with the exponent of
 * the last in *es. s has room for 1 + the span of x and y. */
static int add_digits(const char *x, int nx, exp_t ex, const char *y, int ny,
                      exp_t ey, char *s, exp_t *es) {
  if (nx == 0) ex = ey;
  if (ny == 0) ey = ex;
  exp_t e = (ex < ey) ? ex : ey, top = (ex + nx > ey + ny) ? ex + nx : ey + ny;
  int n = (int) (top - e + 1), carry = 0;
  for (exp_t k = e; k <= top; k++) {
    int t = carry;
    if (k >= ex && k < ex + nx) t += x[ex + nx - 1 - k] - '0';
    if (k >= ey && k < ey + ny) t += y[ey + ny - 1 - k] - '0';
    s[top - k] = (char) ('0' + t % 10);
    carry = t / 10;
  }
  if (s[0] == '0') memmove(s, s + 1, (size_t) --n);
  *es = e;
  return n;
}

/* The sign of x * 10^ex - y * 10^ey, digits as for add_digits */
static int cmp_digits(const char *x, int nx, exp_t ex, const char *y, int ny,
                      exp_t ey) {
  if (ex + nx != ey + ny) return (ex + nx > ey + ny) ? 1 : -1;
  for (int i = 0; i < nx || i < ny; i++) {
    char cx = (i < nx) ? x[i] : '0', cy = (i < ny) ? y[i] : '0';
    if (cx != cy) return (cx > cy) ? 1 : -1;
  }
  return 0;
}

/* d[0..n) * 10^e, plus a little if 'more', lies between the adjacent
 * doubles a < b (b may be Inf). It rounds to the nearer, or to the even
 * one if halfway: twice it is compared with a + b, exactly. */
static double halfway_strtod(const char *d, int n, exp_t e, int more,
                             double a, double b) {
  char da[MAX_SIG_DIGITS], db[MAX_SIG_DIGITS + 2], dh[MAX_SIG_DIGITS],
      sum[2 * MAX_SIG_DIGITS + 4], twice[MAX_SIG_DIGITS + 4];
  int na = 0, nb;
  exp_t ea = 0, eb, es, ew;
  if (a > 0) na = exact_digits(a, da, &ea);
  if (b <= DBL_MAX) {
    nb = exact_digits(b, db, &eb);
  } else { /* a is DBL_MAX: the halfway point is that to 2^1024 */
    int nh = exact_digits(0x1p1023, dh, &eb);
    nb = add_digits(dh, nh, eb, dh, nh, eb, db, &eb);
  }
  int ns = add_digits(da, na, ea, db, nb, eb, sum, &es),
      nw = add_digits(d, n, e, d, n, e, twice, &ew),
      c = cmp_digits(twice, nw, ew, sum, ns, es);
  if (c == 0) {
    if (more) {
      c = 1;
    } else { /* exactly halfway: to even */
      uint64_t u;
      memcpy(&u, &a, sizeof(u));
      c = (u & 1) ? 1 : -1;
    }
  }
  return (c < 0) ? a : b;
}

/* sig[0..nsig), without leading or trailing zeros, times 10^expn, plus a
 * little if 'more' (a non-zero digit after the first MAX_SIG_DIGITS) */
static double digits_strtod(const char *sig, int nsig, exp_t expn, int more) {
  int k = SHORT_DIGITS - 1, i;
  char t[SHORT_DIGITS];
  if (nsig == 0) return 0.0;
  /* Past these the value rounds to Inf or to 0 whatever its digits: it is
   * at least 1e309, or below 1e-330. */
  if (expn + nsig > 310) return HUGE_VAL;
  if (expn + nsig < -330) return 0.0;
  if (nsig <= SHORT_DIGITS) return short_strtod(sig, nsig, expn);
  /* Strictly between t and t + 1 (times 10^(expn + nsig - k)), for t the
   * first k digits: when those convert to the same double, so does the
   * number. */
  double a = short_strtod(sig, k, expn + nsig - k), b;
  memcpy(t, sig, (size_t) k);
  for (i = k - 1; i >= 0 && t[i] == '9'; i--) t[i] = '0';
  if (i >= 0) {
    t[i]++;
    b = short_strtod(t, k, expn + nsig - k);
  } else { /* t + 1 is 10^k */
    t[0] = '1';
    b = short_strtod(t, 1, expn + nsig);
  }
  return (a == b) ? a : halfway_strtod(sig, nsig, expn, more, a, b);
}

/* When p starts with a decimal in C99's syntax (optional white space, a
 * sign, digits with an optional point, an optional exponent), sets
 * *value to it, or to NA when it does not take the whole string, as
 * strtod() would leave the rest, and returns 1. Otherwise returns 0, and
 * strtod() can be given p. */
static int decimal_strtod(const char *p, double *value) {
  char sig[MAX_SIG_DIGITS];
  int nsig = 0, more = 0, ndigits = 0, neg = 0, point = 0;
  exp_t expn = 0, zeros = 0;
  while (*p == ' ' || (*p >= '\t' && *p <= '\r')) p++;
  if (*p == '+' || *p == '-') neg = (*p++ == '-');
  if (p[0] == '0' && (p[1] == 'x' || p[1] == 'X')) return 0;
  for (;; p++) {
    if (*p == '.' && !point) {
      point = 1;
      continue;
    }
    if (*p < '0' || *p > '9') break;
    ndigits++;
    if (point) expn--;
    if (*p == '0') { /* leading zeros are dropped, trailing ones held */
      if (nsig > 0) zeros++;
      continue;
    }
    for (; zeros > 0; zeros--) {
      if (nsig < MAX_SIG_DIGITS) sig[nsig++] = '0';
      else expn++;
    }
    if (nsig < MAX_SIG_DIGITS) {
      sig[nsig++] = *p;
    } else {
      expn++;
      more = 1;
    }
  }
  if (ndigits == 0) return 0;
  expn += zeros;
  if (*p == 'e' || *p == 'E') {
    const char *q = p + 1;
    int eneg = 0;
    exp_t e = 0;
    if (*q == '+' || *q == '-') eneg = (*q++ == '-');
    if (*q >= '0' && *q <= '9') {
      for (; *q >= '0' && *q <= '9'; q++) {
        if (e < 100000000) e = 10 * e + (*q - '0');
      }
      expn += eneg ? -e : e;
      p = q;
    }
  }
  if (*p != '\0') {
    *value = NA_REAL;
    return 1;
  }
  double v = digits_strtod(sig, nsig, expn, more);
  *value = neg ? -v : v;
  return 1;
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
    if (decimal_strtod(p, &po[i])) continue;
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
SEXP oracle_mp_special(SEXP fn, SEXP x, SEXP y, SEXP r, SEXP mixed_from);
SEXP oracle_mp_bessel(SEXP kind, SEXP x, SEXP nu, SEXP scaled, SEXP r, SEXP mixed_from);
SEXP oracle_mp_dist(SEXP dist, SEXP what, SEXP x, SEXP pars, SEXP lower, SEXP logp, SEXP r, SEXP mixed_from, SEXP perturb);
SEXP oracle_mp_qcheck(SEXP dist, SEXP pars, SEXP lower, SEXP logp, SEXP p, SEXP xr, SEXP lo, SEXP hi, SEXP perturb);
SEXP oracle_mp_qdiscrete(SEXP dist, SEXP pars, SEXP lower, SEXP logp, SEXP p, SEXP k);
SEXP oracle_mpfr_version(void);
SEXP oracle_mp_gamma_inc(SEXP a, SEXP y);
SEXP oracle_pcre_match(SEXP pattern, SEXP subject, SEXP offset, SEXP flags);
SEXP oracle_pcre_info(SEXP pattern, SEXP flags);
SEXP oracle_pcre_version(void);
SEXP oracle_wcase(SEXP cps, SEXP upper);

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
  {"oracle_mp_special", (DL_FUNC) &oracle_mp_special, 5},
  {"oracle_mp_bessel", (DL_FUNC) &oracle_mp_bessel, 6},
  {"oracle_mp_dist", (DL_FUNC) &oracle_mp_dist, 9},
  {"oracle_mp_qcheck", (DL_FUNC) &oracle_mp_qcheck, 9},
  {"oracle_mp_qdiscrete", (DL_FUNC) &oracle_mp_qdiscrete, 6},
  {"oracle_mpfr_version", (DL_FUNC) &oracle_mpfr_version, 0},
  {"oracle_mp_gamma_inc", (DL_FUNC) &oracle_mp_gamma_inc, 2},
  {"oracle_pcre_match", (DL_FUNC) &oracle_pcre_match, 4},
  {"oracle_pcre_info", (DL_FUNC) &oracle_pcre_info, 2},
  {"oracle_pcre_version", (DL_FUNC) &oracle_pcre_version, 0},
  {"oracle_wcase", (DL_FUNC) &oracle_wcase, 2},
  {NULL, NULL, 0}
};

void R_init_oracle(DllInfo *dll) {
  R_registerRoutines(dll, NULL, call_methods, NULL, NULL);
  R_useDynamicSymbols(dll, FALSE);
}
