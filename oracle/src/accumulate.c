/* Models of R's accumulators for the Stage 9 harness "accumulators":
 * the algorithm R documents (?sum: "Where possible extended-precision
 * accumulators are used"; ?.Machine: R uses long double "for
 * accumulators in e.g. sum"), run in this platform's long double, and
 * in double, as where long double is double (macOS and Windows on
 * arm64). They are written from the documentation and the shape of
 * R's loops (src/main/summary.c, cum.c, src/library/stats/src/cov.c),
 * not copied: in particular the conversion back to double is C's,
 * which rounds to nearest, where R may add tests of its own.
 *
 * Each returns c(value, beyond): beyond is 1 when an accumulator held a
 * value past DBL_MAX at some point, which only long double can. */
#include <float.h>
#include <math.h>
#include <string.h>

#include <R.h>
#include <Rinternals.h>

typedef long double ld;

static SEXP pair(double value, int beyond) {
  SEXP out = allocVector(REALSXP, 2);
  REAL(out)[0] = value;
  REAL(out)[1] = beyond;
  return out;
}

/* A finite long double past the range of double. */
static int past(ld s) {
  return isfinite(s) && fabsl(s) > (ld) DBL_MAX;
}

/* sum(x, na.rm): one accumulator, then a conversion to double. */
SEXP oracle_model_sum(SEXP x, SEXP narm_, SEXP wide_) {
  int narm = asLogical(narm_), wide = asLogical(wide_), beyond = 0;
  const double *px = REAL(x);
  R_xlen_t n = XLENGTH(x);
  if (wide) {
    ld s = 0.0;
    for (R_xlen_t i = 0; i < n; i++) {
      if (!narm || !isnan(px[i])) s += px[i];
      beyond |= past(s);
    }
    return pair((double) s, beyond);
  }
  double s = 0.0;
  for (R_xlen_t i = 0; i < n; i++) {
    if (!narm || !isnan(px[i])) s += px[i];
  }
  return pair(s, 0);
}

/* prod(x, na.rm) */
SEXP oracle_model_prod(SEXP x, SEXP narm_, SEXP wide_) {
  int narm = asLogical(narm_), wide = asLogical(wide_), beyond = 0;
  R_xlen_t n = XLENGTH(x);
  int integer = TYPEOF(x) == INTSXP;
  if (wide) {
    ld s = 1.0;
    for (R_xlen_t i = 0; i < n; i++) {
      double v = integer ? (INTEGER(x)[i] == NA_INTEGER ? NA_REAL : (double) INTEGER(x)[i]) : REAL(x)[i];
      if (integer && ISNA(v)) {
        if (narm) continue;
        return pair(NA_REAL, beyond);
      }
      if (!narm || !isnan(v)) s *= v;
      beyond |= past(s);
    }
    return pair((double) s, beyond);
  }
  double s = 1.0;
  for (R_xlen_t i = 0; i < n; i++) {
    double v = integer ? (INTEGER(x)[i] == NA_INTEGER ? NA_REAL : (double) INTEGER(x)[i]) : REAL(x)[i];
    if (integer && ISNA(v)) {
      if (narm) continue;
      return pair(NA_REAL, 0);
    }
    if (!narm || !isnan(v)) s *= v;
  }
  return pair(s, 0);
}

/* cumsum(x): each partial sum converted to double. */
SEXP oracle_model_cumsum(SEXP x, SEXP wide_) {
  int wide = asLogical(wide_), beyond = 0;
  const double *px = REAL(x);
  R_xlen_t n = XLENGTH(x);
  SEXP out = PROTECT(allocVector(REALSXP, n + 1));
  double *po = REAL(out);
  if (wide) {
    ld s = 0.0;
    for (R_xlen_t i = 0; i < n; i++) {
      s += px[i];
      po[i] = (double) s;
      beyond |= past(s);
    }
  } else {
    double s = 0.0;
    for (R_xlen_t i = 0; i < n; i++) {
      s += px[i];
      po[i] = s;
    }
  }
  po[n] = beyond;
  UNPROTECT(1);
  return out;
}

/* mean(x) of doubles: the sum divided by n, then the mean of the
 * residuals added, as R does to gain accuracy; when the sum is not
 * finite, the sum of x[i] / n instead. Of integers: the sum divided by
 * n. */
SEXP oracle_model_mean(SEXP x, SEXP wide_) {
  int wide = asLogical(wide_), beyond = 0;
  R_xlen_t n = XLENGTH(x);
  if (TYPEOF(x) == INTSXP) {
    const int *px = INTEGER(x);
    if (wide) {
      ld s = 0.0;
      for (R_xlen_t i = 0; i < n; i++) {
        if (px[i] == NA_INTEGER) return pair(NA_REAL, 0);
        s += px[i];
      }
      return pair((double) (s / n), 0);
    }
    double s = 0.0;
    for (R_xlen_t i = 0; i < n; i++) {
      if (px[i] == NA_INTEGER) return pair(NA_REAL, 0);
      s += px[i];
    }
    return pair(s / n, 0);
  }
  const double *px = REAL(x);
  if (wide) {
    ld s = 0.0;
    for (R_xlen_t i = 0; i < n; i++) {
      s += px[i];
      beyond |= past(s);
    }
    int finite_s = isfinite((double) s);
    if (finite_s) {
      s /= n;
    } else {
      s = 0.0;
      for (R_xlen_t i = 0; i < n; i++) s += px[i] / n;
    }
    if (finite_s && isfinite((double) s)) {
      ld t = 0.0;
      for (R_xlen_t i = 0; i < n; i++) t += (px[i] - s);
      s += t / n;
    } else if (isfinite((double) s)) {
      ld t = 0.0;
      for (R_xlen_t i = 0; i < n; i++) t += (px[i] - s) / n;
      s += t;
    }
    return pair((double) s, beyond);
  }
  double s = 0.0;
  for (R_xlen_t i = 0; i < n; i++) s += px[i];
  int finite_s = isfinite(s);
  if (finite_s) {
    s /= n;
  } else {
    s = 0.0;
    for (R_xlen_t i = 0; i < n; i++) s += px[i] / n;
  }
  if (finite_s && isfinite(s)) {
    double t = 0.0;
    for (R_xlen_t i = 0; i < n; i++) t += (px[i] - s);
    s += t / n;
  } else if (isfinite(s)) {
    double t = 0.0;
    for (R_xlen_t i = 0; i < n; i++) t += (px[i] - s) / n;
    s += t;
  }
  return pair(s, 0);
}

/* var(x): the mean in two passes, then the sum of squared deviations
 * divided by n - 1. NA when an element is NA or NaN. Where long double
 * is double a compiler may fuse a product with its sum into one fused
 * multiply-add (C11 6.5p8, FP_CONTRACT), and need not do so for every
 * element: clang -O2 on arm64 adds the products of its unrolled loop
 * unfused and fuses those of the remainder loop. So the products of the
 * last 'tail' elements are fused. */
#pragma STDC FP_CONTRACT OFF
SEXP oracle_model_var(SEXP x, SEXP wide_, SEXP tail_) {
  int wide = asLogical(wide_);
  const double *px = REAL(x);
  R_xlen_t n = XLENGTH(x), tail = (R_xlen_t) asInteger(tail_);
  if (n < 2) return pair(NA_REAL, 0);
  for (R_xlen_t i = 0; i < n; i++) {
    if (isnan(px[i])) return pair(NA_REAL, 0);
  }
  if (wide) {
    ld sum = 0.0, tmp;
    for (R_xlen_t i = 0; i < n; i++) sum += px[i];
    tmp = sum / n;
    if (isfinite((double) tmp)) {
      sum = 0.0;
      for (R_xlen_t i = 0; i < n; i++) sum += (px[i] - tmp);
      tmp = tmp + sum / n;
    }
    ld m = (double) tmp;
    sum = 0.0;
    for (R_xlen_t i = 0; i < n; i++) {
      ld d = px[i] - m;
      if (i >= n - tail) {
        sum = fmal(d, d, sum);
      } else {
        volatile ld p = d * d;
        sum += p;
      }
    }
    return pair((double) (sum / (n - 1)), 0);
  }
  double sum = 0.0, tmp;
  for (R_xlen_t i = 0; i < n; i++) sum += px[i];
  tmp = sum / n;
  if (isfinite(tmp)) {
    sum = 0.0;
    for (R_xlen_t i = 0; i < n; i++) sum += (px[i] - tmp);
    tmp = tmp + sum / n;
  }
  double m = tmp;
  sum = 0.0;
  for (R_xlen_t i = 0; i < n; i++) {
    double d = px[i] - m;
    if (i >= n - tail) {
      sum = fma(d, d, sum);
    } else {
      volatile double p = d * d;
      sum += p;
    }
  }
  return pair(sum / (n - 1), 0);
}
