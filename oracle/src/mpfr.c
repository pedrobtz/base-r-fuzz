/* Stage 11: references for R's special functions and distributions,
 * computed with MPFR.
 *
 * Every reference is a real number computed at a working precision p
 * and again at 2p, doubling p until the two agree to within 2^-30 of an
 * ulp of the double they round to (Ziv's strategy). MPFR's own
 * functions (gamma, lgamma, log1p, expm1, erfc, jn, yn, ...) are
 * correctly rounded at any precision; the series and continued
 * fractions written here converge to 2^-p relative, so cancellation
 * shows up as a difference between p and 2p and raises p. Asymptotic
 * expansions are used only where their truncation error is below
 * 2^-200 of the result's scale, which the doubling cannot see, so it is
 * checked term by term.
 *
 * An evaluator returns 0 when it computed a value and ORACLE_OUT when
 * the input is outside what it can compute (a series too long, an
 * expansion that does not converge, MPFR's exponent range): the
 * harness then skips the check and counts the input as unchecked.
 *
 * The error of R's double r against the reference v is (r - v) /
 * ulp(v), the ulp of the binade of v in double (2^-1074 below
 * DBL_MIN), signed, computed in MPFR. */
#include <float.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include <gmp.h>
#include <mpfr.h>

#include <R.h>
#include <Rinternals.h>

#define ORACLE_OK 0
#define ORACLE_OUT 1
#define START_PREC 128
#define MAX_PREC 65536
#define MAX_ITER 2000000L
/* An asymptotic expansion must reach terms below 2^-ASYM_BITS. */
#define ASYM_BITS 200

/* A CPU-time budget per entry point: past it, the oracle gives up
 * (ORACLE_OUT, an NA reference) instead of holding a harness for
 * minutes on, say, a continued fraction for b = 2e12. */
#define BUDGET_SECONDS 2.0
static clock_t deadline;
static int late(void) { return clock() > deadline; }

static void mp_setup(void) {
  deadline = clock() + (clock_t) (BUDGET_SECONDS * CLOCKS_PER_SEC);
  mpfr_set_emin(mpfr_get_emin_min());
  mpfr_set_emax(mpfr_get_emax_max());
  mpfr_clear_flags();
}

/* --- Arguments and the Ziv loop ------------------------------------ */

typedef struct {
  int fn;          /* what to compute, per family */
  int dist;        /* distributions: which one */
  double x;        /* the argument */
  double par[3];   /* parameters */
  int lower, logp; /* distributions: tail and scale */
  int scaled;      /* Bessel: expon.scaled */
} args_t;

typedef int (*evalfn)(mpfr_t out, const args_t *A, mpfr_prec_t p);

/* The double-precision ulp of v's binade, as an exponent: ulp = 2^e. */
static long ulp_exp(const mpfr_t v) {
  if (mpfr_zero_p(v)) return -1074;
  long e = (long) mpfr_get_exp(v) - 1; /* v in [2^e, 2^(e+1)) */
  if (e < -1022) e = -1022;
  return e - 52;
}

/* Do a and b (b the more precise) agree to 2^-30 ulp? */
static int agree(const mpfr_t a, const mpfr_t b) {
  if (mpfr_nan_p(a) || mpfr_nan_p(b)) return mpfr_nan_p(a) && mpfr_nan_p(b);
  if (mpfr_inf_p(a) || mpfr_inf_p(b)) return mpfr_equal_p(a, b);
  if (mpfr_zero_p(a) && mpfr_zero_p(b)) return 1;
  mpfr_t d;
  mpfr_init2(d, mpfr_get_prec(b) + 8);
  mpfr_sub(d, a, b, MPFR_RNDN);
  int ok;
  if (mpfr_zero_p(d)) {
    ok = 1;
  } else {
    long ue = ulp_exp(b);
    ok = (long) mpfr_get_exp(d) <= ue - 30;
  }
  mpfr_clear(d);
  return ok;
}

/* Bits to add to the working precision so that sums of terms as large
 * as the inputs allow (lgamma(a), a log y, ...) keep p bits after
 * cancelling: log2 of (1 + sum |v|)(1 + max |log |v||) over the inputs.
 * Without them, lgamma(a) + lgamma(b) - lgamma(a + b) for a = 1e153
 * and b = 8.7 cancels to exactly 0 at 128 and 256 bits alike, and the
 * doubling takes the two zeros for agreement. */
static mpfr_prec_t guard_bits(const args_t *A) {
  double v[4] = {A->x, A->par[0], A->par[1], A->par[2]}, s = 0, l = 0;
  for (int i = 0; i < 4; i++) {
    double a = fabs(v[i]);
    if (!R_FINITE(a) || a == 0) continue;
    s += a;
    if (fabs(log(a)) > l) l = fabs(log(a));
  }
  if (!R_FINITE(s)) s = DBL_MAX;
  return (mpfr_prec_t) ceil(log2(1 + s) + log2(1 + l)) + 8;
}

/* out gets precision of the last evaluation. Returns ORACLE_OK or
 * ORACLE_OUT. hint: a starting precision, 0 for the default. */
static int ziv(mpfr_t out, evalfn f, const args_t *A, mpfr_prec_t hint) {
  mpfr_prec_t p = hint > START_PREC ? hint : START_PREC;
  p += guard_bits(A);
  if (p > MAX_PREC / 2) p = MAX_PREC / 2;
  mpfr_t v1, v2;
  mpfr_init2(v1, p);
  if (f(v1, A, p) != ORACLE_OK) {
    mpfr_clear(v1);
    return ORACLE_OUT;
  }
  for (;;) {
    p *= 2;
    if (p > MAX_PREC || late()) {
      mpfr_clear(v1);
      return ORACLE_OUT;
    }
    mpfr_init2(v2, p);
    if (f(v2, A, p) != ORACLE_OK) {
      mpfr_clear(v1);
      mpfr_clear(v2);
      return ORACLE_OUT;
    }
    if (agree(v1, v2)) {
      mpfr_set_prec(out, p);
      mpfr_set(out, v2, MPFR_RNDN);
      mpfr_clear(v1);
      mpfr_clear(v2);
      return ORACLE_OK;
    }
    mpfr_swap(v1, v2);
    mpfr_clear(v2);
  }
}

/* (r - v) / ulp(v). 0 when r is v rounded; Inf when r is infinite and v
 * rounds to a finite double, or the reverse. */
static double ulps(double r, const mpfr_t v) {
  if (mpfr_nan_p(v) || ISNAN(r)) return R_NaN;
  double vd = mpfr_get_d(v, MPFR_RNDN);
  if (isinf(vd) || isinf(r)) {
    if (r == vd) return 0;
    if (isinf(r)) return r > 0 ? R_PosInf : R_NegInf;
  }
  mpfr_t d;
  mpfr_init2(d, mpfr_get_prec(v) + 1200);
  mpfr_set_d(d, r, MPFR_RNDN);
  mpfr_sub(d, d, v, MPFR_RNDN);
  long ue = mpfr_inf_p(v) ? 971 : ulp_exp(v);
  if (ue > 971) ue = 971;
  mpfr_mul_2si(d, d, -ue, MPFR_RNDN);
  double e = mpfr_get_d(d, MPFR_RNDN);
  mpfr_clear(d);
  return e;
}

/* The mixed forward-backward error (Higham, Accuracy and Stability of
 * Numerical Algorithms, 2nd ed., section 1.5): |r - f(v)| / (ulp(f(v))
 * + S), S the sum over the perturbable inputs v_i of the largest
 * |f(v_i +- 1 ulp) - f(v)|. 1 or less when r is within an ulp of f at
 * inputs each within an ulp of v (S is the mean of the two sides of
 * each input, summed). mask: which of x, par[0], par[1], par[2]
 * (bits 0 to 3) may be perturbed. */
static double mixed(double r, const mpfr_t v, evalfn f, const args_t *A, int mask, mpfr_prec_t hint) {
  if (ISNAN(r) || mpfr_nan_p(v)) return R_NaN;
  mpfr_t S, d, w;
  mpfr_init2(S, 128);
  mpfr_init2(d, mpfr_get_prec(v) + 1200);
  mpfr_set_ui(S, 0, MPFR_RNDN);
  int hit = 0; /* a neighbour's f rounds to r */
  for (int i = 0; i < 4; i++) {
    if (!(mask & (1 << i))) continue;
    for (int side = -1; side <= 1; side += 2) {
      args_t B = *A;
      double *vi = i == 0 ? &B.x : &B.par[i - 1];
      double nv = nextafter(*vi, side < 0 ? R_NegInf : R_PosInf);
      if (!R_FINITE(nv) || !R_FINITE(*vi)) continue;
      *vi = nv;
      mpfr_init2(w, START_PREC);
      if (ziv(w, f, &B, hint) == ORACLE_OK && !mpfr_nan_p(w)) {
        if (mpfr_get_d(w, MPFR_RNDN) == r) hit = 1;
        if (!mpfr_inf_p(w) && !mpfr_inf_p(v)) {
          mpfr_sub(d, w, v, MPFR_RNDN);
          mpfr_abs(d, d, MPFR_RNDN);
          mpfr_add(S, S, d, MPFR_RNDN);
        }
      }
      mpfr_clear(w);
    }
  }
  /* S holds both sides of every input: their mean is within a factor
   * 2 of the larger side, which is all a tolerance needs. */
  mpfr_div_2ui(S, S, 1, MPFR_RNDN);
  double out;
  if (hit) {
    out = 0;
  } else if (isinf(r) || mpfr_inf_p(v)) {
    out = mpfr_get_d(v, MPFR_RNDN) == r ? 0 : R_PosInf;
  } else {
    mpfr_set_d(d, r, MPFR_RNDN);
    mpfr_sub(d, d, v, MPFR_RNDN);
    mpfr_abs(d, d, MPFR_RNDN);
    mpfr_t u;
    mpfr_init2(u, 128);
    mpfr_set_ui(u, 1, MPFR_RNDN);
    mpfr_mul_2si(u, u, ulp_exp(v), MPFR_RNDN);
    mpfr_add(S, S, u, MPFR_RNDN);
    mpfr_div(d, d, S, MPFR_RNDN);
    out = mpfr_get_d(d, MPFR_RNDN);
    mpfr_clear(u);
  }
  mpfr_clear(S);
  mpfr_clear(d);
  return out;
}

/* --- Small helpers -------------------------------------------------- */

/* log|Gamma(a)| at precision p */
static void lgam(mpfr_t rop, const mpfr_t a) {
  int s;
  mpfr_lgamma(rop, &s, a, MPFR_RNDN);
}

/* rop = log B(a, b) for a, b > 0, at rop's precision. */
static void lbeta_mp(mpfr_t rop, const mpfr_t a, const mpfr_t b) {
  mpfr_prec_t p = mpfr_get_prec(rop);
  mpfr_t s, t, u;
  mpfr_init2(s, mpfr_get_prec(a) + mpfr_get_prec(b) + 2200);
  mpfr_init2(t, p);
  mpfr_init2(u, p);
  mpfr_add(s, a, b, MPFR_RNDN);
  lgam(t, a);
  lgam(u, b);
  mpfr_add(t, t, u, MPFR_RNDN);
  lgam(u, s);
  mpfr_sub(rop, t, u, MPFR_RNDN);
  mpfr_clear(s);
  mpfr_clear(t);
  mpfr_clear(u);
}

/* --- Special functions ------------------------------------------------ */

enum { SF_GAMMA, SF_LGAMMA, SF_BETA, SF_LBETA, SF_LOG1P, SF_EXPM1, SF_DIGAMMA };

static int eval_special(mpfr_t out, const args_t *A, mpfr_prec_t p) {
  mpfr_t x, y, t;
  mpfr_init2(x, 64);
  mpfr_init2(y, 64);
  mpfr_init2(t, p + 32);
  mpfr_set_d(x, A->x, MPFR_RNDN);
  mpfr_set_d(y, A->par[0], MPFR_RNDN);
  int st = ORACLE_OK;
  switch (A->fn) {
  case SF_GAMMA: mpfr_gamma(out, x, MPFR_RNDN); break;
  case SF_LGAMMA: lgam(out, x); break;
  case SF_LOG1P: mpfr_log1p(out, x, MPFR_RNDN); break;
  case SF_EXPM1: mpfr_expm1(out, x, MPFR_RNDN); break;
  case SF_DIGAMMA: mpfr_digamma(out, x, MPFR_RNDN); break;
  case SF_LBETA:
  case SF_BETA:
    /* a, b > 0 and finite: the harness handles the rest. */
    if (!(A->x > 0 && A->par[0] > 0) || !R_FINITE(A->x) || !R_FINITE(A->par[0])) {
      st = ORACLE_OUT;
      break;
    }
    lbeta_mp(t, x, y);
    if (A->fn == SF_LBETA) {
      mpfr_set(out, t, MPFR_RNDN);
    } else {
      mpfr_exp(out, t, MPFR_RNDN);
    }
    break;
  default: st = ORACLE_OUT;
  }
  mpfr_clear(x);
  mpfr_clear(y);
  mpfr_clear(t);
  return st;
}

/* --- Bessel functions ------------------------------------------------ */

enum { BS_J, BS_Y, BS_I, BS_K };

/* The power series sum_k s^k (x/2)^(2k+nu) / (k! Gamma(k+nu+1)), s = -1
 * for J and +1 for I, for x > 0 and nu not a negative integer. */
static int bessel_series(mpfr_t rop, const mpfr_t nu, const mpfr_t x, int s, mpfr_prec_t p) {
  mpfr_t h, h2, t, sum, mx, a, k_nu;
  mpfr_inits2(p, h, h2, t, sum, mx, a, k_nu, (mpfr_ptr) 0);
  int sg;
  mpfr_div_2ui(h, x, 1, MPFR_RNDN);
  mpfr_sqr(h2, h, MPFR_RNDN);
  /* t0 = sign * exp(nu log(x/2) - lgamma(nu + 1)) */
  mpfr_add_ui(a, nu, 1, MPFR_RNDN);
  mpfr_lgamma(t, &sg, a, MPFR_RNDN);
  mpfr_log(a, h, MPFR_RNDN);
  mpfr_mul(a, a, nu, MPFR_RNDN);
  mpfr_sub(a, a, t, MPFR_RNDN);
  mpfr_exp(t, a, MPFR_RNDN);
  if (sg < 0) mpfr_neg(t, t, MPFR_RNDN);
  mpfr_set(sum, t, MPFR_RNDN);
  mpfr_abs(mx, t, MPFR_RNDN);
  double nud = mpfr_get_d(nu, MPFR_RNDN), hd = mpfr_get_d(h, MPFR_RNDN);
  int st = ORACLE_OK;
  for (long k = 1;; k++) {
    if (k > MAX_ITER || late()) {
      st = ORACLE_OUT;
      break;
    }
    mpfr_add_si(k_nu, nu, k, MPFR_RNDN);
    mpfr_mul_si(k_nu, k_nu, k, MPFR_RNDN);
    mpfr_mul(t, t, h2, MPFR_RNDN);
    mpfr_div(t, t, k_nu, MPFR_RNDN);
    if (s < 0) mpfr_neg(t, t, MPFR_RNDN);
    mpfr_add(sum, sum, t, MPFR_RNDN);
    if (mpfr_cmpabs(t, mx) > 0) mpfr_abs(mx, t, MPFR_RNDN);
    /* past the largest term and below 2^-(p+10) of it */
    if ((double) k * ((double) k + nud) > 2 * hd * hd && (double) k + nud > 0) {
      if (mpfr_zero_p(t)) break;
      if ((long) mpfr_get_exp(t) < (long) mpfr_get_exp(mx) - (long) p - 10) break;
    }
  }
  mpfr_set(rop, sum, MPFR_RNDN);
  mpfr_clears(h, h2, t, sum, mx, a, k_nu, (mpfr_ptr) 0);
  return st;
}

/* Hankel's expansions for large x: P and Q of A&S 9.2.5-9.2.6 for J and
 * Y, or the sum of A&S 9.7.1 (I, sign -1) and 9.7.2 (K, sign +1). The
 * terms must fall below 2^-ASYM_BITS before they start to grow. */
static int hankel_PQ(mpfr_t P, mpfr_t Q, const mpfr_t nu, const mpfr_t x, mpfr_prec_t p) {
  mpfr_t mu, c, f, pk;
  mpfr_inits2(p, mu, c, f, pk, (mpfr_ptr) 0);
  mpfr_sqr(mu, nu, MPFR_RNDN);
  mpfr_mul_2ui(mu, mu, 2, MPFR_RNDN);
  mpfr_set_ui(c, 1, MPFR_RNDN);
  mpfr_set_ui(P, 1, MPFR_RNDN);
  mpfr_set_ui(Q, 0, MPFR_RNDN);
  int st = ORACLE_OUT;
  mpfr_t prev;
  mpfr_init2(prev, p);
  mpfr_set_ui(prev, 1, MPFR_RNDN);
  for (long k = 1; k < 100000; k++) {
    /* c_k = c_{k-1} (mu - (2k-1)^2) / (8 k x) */
    mpfr_set_si(f, 2 * k - 1, MPFR_RNDN);
    mpfr_sqr(f, f, MPFR_RNDN);
    mpfr_sub(f, mu, f, MPFR_RNDN);
    mpfr_mul(c, c, f, MPFR_RNDN);
    mpfr_div_si(c, c, 8 * k, MPFR_RNDN);
    mpfr_div(c, c, x, MPFR_RNDN);
    if (mpfr_zero_p(c)) {
      st = ORACLE_OK;
      break;
    }
    if ((long) mpfr_get_exp(c) < -ASYM_BITS) {
      st = ORACLE_OK;
      break;
    }
    if (k > 2 && mpfr_cmpabs(c, prev) > 0) break; /* diverging */
    mpfr_set(prev, c, MPFR_RNDN);
    /* P = sum (-1)^j c_2j, Q = sum (-1)^j c_(2j+1) */
    long j = k / 2;
    mpfr_set(pk, c, MPFR_RNDN);
    if (j % 2) mpfr_neg(pk, pk, MPFR_RNDN);
    if (k % 2 == 0) mpfr_add(P, P, pk, MPFR_RNDN);
    else mpfr_add(Q, Q, pk, MPFR_RNDN);
  }
  mpfr_clears(mu, c, f, pk, prev, (mpfr_ptr) 0);
  return st;
}

/* sum_k (sgn)^k c_k for I (sgn -1) and K (sgn +1), A&S 9.7.1-9.7.2 */
static int hankel_IK(mpfr_t S, const mpfr_t nu, const mpfr_t x, int sgn, mpfr_prec_t p) {
  mpfr_t mu, c, f, prev;
  mpfr_inits2(p, mu, c, f, prev, (mpfr_ptr) 0);
  mpfr_sqr(mu, nu, MPFR_RNDN);
  mpfr_mul_2ui(mu, mu, 2, MPFR_RNDN);
  mpfr_set_ui(c, 1, MPFR_RNDN);
  mpfr_set_ui(S, 1, MPFR_RNDN);
  mpfr_set_ui(prev, 1, MPFR_RNDN);
  int st = ORACLE_OUT;
  for (long k = 1; k < 100000; k++) {
    mpfr_set_si(f, 2 * k - 1, MPFR_RNDN);
    mpfr_sqr(f, f, MPFR_RNDN);
    mpfr_sub(f, mu, f, MPFR_RNDN);
    mpfr_mul(c, c, f, MPFR_RNDN);
    mpfr_div_si(c, c, 8 * k, MPFR_RNDN);
    mpfr_div(c, c, x, MPFR_RNDN);
    if (sgn < 0) mpfr_neg(c, c, MPFR_RNDN);
    if (mpfr_zero_p(c) || (long) mpfr_get_exp(c) < -ASYM_BITS) {
      st = ORACLE_OK;
      break;
    }
    if (k > 2 && mpfr_cmpabs(c, prev) > 0) break;
    mpfr_set(prev, c, MPFR_RNDN);
    mpfr_add(S, S, c, MPFR_RNDN);
  }
  mpfr_clears(mu, c, f, prev, (mpfr_ptr) 0);
  return st;
}

/* sin(pi nu) and cos(pi nu) for a double nu, reduced exactly. */
static void sincospi_d(mpfr_t s, mpfr_t c, double nu, mpfr_prec_t p) {
  double n = nearbyint(nu), f = nu - n; /* exact */
  mpfr_t t;
  mpfr_init2(t, p);
  mpfr_const_pi(t, MPFR_RNDN);
  mpfr_mul_d(t, t, f, MPFR_RNDN);
  mpfr_sin_cos(s, c, t, MPFR_RNDN);
  if (fmod(fabs(n), 2) == 1) {
    mpfr_neg(s, s, MPFR_RNDN);
    mpfr_neg(c, c, MPFR_RNDN);
  }
  mpfr_clear(t);
}

/* J_nu or Y_nu for large x by Hankel's expansion: amplitude
 * sqrt(2/(pi x)), phase chi = x - (nu/2 + 1/4) pi. */
static int bessel_JY_asym(mpfr_t rop, int kind, double nu, const mpfr_t x, mpfr_prec_t p) {
  mpfr_t P, Q, nm, sx, cx, sc, cc, schi, cchi, amp, t;
  mpfr_inits2(p, P, Q, nm, sx, cx, sc, cc, schi, cchi, amp, t, (mpfr_ptr) 0);
  mpfr_set_d(nm, nu, MPFR_RNDN);
  int st = hankel_PQ(P, Q, nm, x, p);
  if (st == ORACLE_OK) {
    /* c = (nu/2 + 1/4) pi: with a = pi nu/2 (nu/2 is exact),
     * sin c = (sin a + cos a) / sqrt 2, cos c = (cos a - sin a) / sqrt 2 */
    sincospi_d(sx, cx, nu / 2, p);
    mpfr_add(sc, sx, cx, MPFR_RNDN);
    mpfr_sub(cc, cx, sx, MPFR_RNDN);
    mpfr_sqrt_ui(t, 2, MPFR_RNDN);
    mpfr_div(sc, sc, t, MPFR_RNDN);
    mpfr_div(cc, cc, t, MPFR_RNDN);
    mpfr_sin_cos(sx, cx, x, MPFR_RNDN);
    /* cos(chi) = cos x cos c + sin x sin c; sin(chi) = sin x cos c - cos x sin c */
    mpfr_mul(cchi, cx, cc, MPFR_RNDN);
    mpfr_mul(t, sx, sc, MPFR_RNDN);
    mpfr_add(cchi, cchi, t, MPFR_RNDN);
    mpfr_mul(schi, sx, cc, MPFR_RNDN);
    mpfr_mul(t, cx, sc, MPFR_RNDN);
    mpfr_sub(schi, schi, t, MPFR_RNDN);
    mpfr_const_pi(amp, MPFR_RNDN);
    mpfr_mul(amp, amp, x, MPFR_RNDN);
    mpfr_ui_div(amp, 2, amp, MPFR_RNDN);
    mpfr_sqrt(amp, amp, MPFR_RNDN);
    if (kind == BS_J) { /* P cos chi - Q sin chi */
      mpfr_mul(t, Q, schi, MPFR_RNDN);
      mpfr_mul(rop, P, cchi, MPFR_RNDN);
      mpfr_sub(rop, rop, t, MPFR_RNDN);
    } else { /* P sin chi + Q cos chi */
      mpfr_mul(t, Q, cchi, MPFR_RNDN);
      mpfr_mul(rop, P, schi, MPFR_RNDN);
      mpfr_add(rop, rop, t, MPFR_RNDN);
    }
    mpfr_mul(rop, rop, amp, MPFR_RNDN);
  }
  mpfr_clears(P, Q, nm, sx, cx, sc, cc, schi, cchi, amp, t, (mpfr_ptr) 0);
  return st;
}

/* K_n(x) for an integer n >= 0 by A&S 9.6.11. */
static int bessel_K_int(mpfr_t rop, long n, const mpfr_t x, mpfr_prec_t p) {
  mpfr_t h, h2, u, s1, s2, v, Hk, Hnk, g, t, In, nm;
  mpfr_inits2(p, h, h2, u, s1, s2, v, Hk, Hnk, g, t, In, nm, (mpfr_ptr) 0);
  int st = ORACLE_OK;
  mpfr_div_2ui(h, x, 1, MPFR_RNDN);
  mpfr_sqr(h2, h, MPFR_RNDN);
  /* s1 = 1/2 (x/2)^-n sum_{k<n} (n-k-1)!/k! (-x^2/4)^k */
  mpfr_set_ui(s1, 0, MPFR_RNDN);
  if (n > 0) {
    mpfr_fac_ui(u, (unsigned long) (n - 1), MPFR_RNDN);
    mpfr_set(s1, u, MPFR_RNDN);
    for (long k = 1; k < n; k++) {
      mpfr_mul(u, u, h2, MPFR_RNDN);
      mpfr_neg(u, u, MPFR_RNDN);
      mpfr_div_si(u, u, k * (n - k), MPFR_RNDN);
      mpfr_add(s1, s1, u, MPFR_RNDN);
    }
    mpfr_pow_si(t, h, -n, MPFR_RNDN);
    mpfr_mul(s1, s1, t, MPFR_RNDN);
    mpfr_div_2ui(s1, s1, 1, MPFR_RNDN);
  }
  /* (-1)^(n+1) log(x/2) I_n(x) */
  mpfr_set_si(nm, n, MPFR_RNDN);
  st = bessel_series(In, nm, x, +1, p);
  mpfr_log(t, h, MPFR_RNDN);
  mpfr_mul(In, In, t, MPFR_RNDN);
  if (n % 2 == 0) mpfr_neg(In, In, MPFR_RNDN);
  /* (-1)^n 1/2 (x/2)^n sum_k (psi(k+1) + psi(n+k+1)) (x^2/4)^k / (k!(n+k)!) */
  mpfr_const_euler(g, MPFR_RNDN);
  mpfr_set_ui(Hk, 0, MPFR_RNDN);
  mpfr_set_ui(Hnk, 0, MPFR_RNDN);
  for (long j = 1; j <= n; j++) {
    mpfr_set_ui(t, 1, MPFR_RNDN);
    mpfr_div_si(t, t, j, MPFR_RNDN);
    mpfr_add(Hnk, Hnk, t, MPFR_RNDN);
  }
  mpfr_fac_ui(v, (unsigned long) n, MPFR_RNDN);
  mpfr_ui_div(v, 1, v, MPFR_RNDN);
  mpfr_set_ui(s2, 0, MPFR_RNDN);
  mpfr_t mx;
  mpfr_init2(mx, p);
  mpfr_set_ui(mx, 0, MPFR_RNDN);
  double hd = mpfr_get_d(h, MPFR_RNDN);
  for (long k = 0; st == ORACLE_OK; k++) {
    if (k > MAX_ITER || late()) {
      st = ORACLE_OUT;
      break;
    }
    if (k > 0) {
      mpfr_mul(v, v, h2, MPFR_RNDN);
      mpfr_div_si(v, v, k, MPFR_RNDN);
      mpfr_div_si(v, v, n + k, MPFR_RNDN);
      mpfr_set_ui(t, 1, MPFR_RNDN);
      mpfr_div_si(t, t, k, MPFR_RNDN);
      mpfr_add(Hk, Hk, t, MPFR_RNDN);
      mpfr_set_ui(t, 1, MPFR_RNDN);
      mpfr_div_si(t, t, n + k, MPFR_RNDN);
      mpfr_add(Hnk, Hnk, t, MPFR_RNDN);
    }
    /* psi(k+1) + psi(n+k+1) = Hk + Hnk - 2 gamma */
    mpfr_add(t, Hk, Hnk, MPFR_RNDN);
    mpfr_sub(t, t, g, MPFR_RNDN);
    mpfr_sub(t, t, g, MPFR_RNDN);
    mpfr_mul(t, t, v, MPFR_RNDN);
    mpfr_add(s2, s2, t, MPFR_RNDN);
    if (mpfr_cmpabs(t, mx) > 0) mpfr_abs(mx, t, MPFR_RNDN);
    if ((double) k * (double) (n + k) > 2 * hd * hd && k > 2) {
      if (mpfr_zero_p(t) || (long) mpfr_get_exp(t) < (long) mpfr_get_exp(mx) - (long) p - 10) break;
    }
  }
  mpfr_pow_si(t, h, n, MPFR_RNDN);
  mpfr_mul(s2, s2, t, MPFR_RNDN);
  mpfr_div_2ui(s2, s2, 1, MPFR_RNDN);
  if (n % 2) mpfr_neg(s2, s2, MPFR_RNDN);
  mpfr_add(rop, s1, In, MPFR_RNDN);
  mpfr_add(rop, rop, s2, MPFR_RNDN);
  mpfr_clears(h, h2, u, s1, s2, v, Hk, Hnk, g, t, In, nm, mx, (mpfr_ptr) 0);
  return st;
}

/* The series need about 1.5 x (J, Y) or 3 x (K) bits more than the
 * result for their cancellation; beyond SERIES_X they are not tried. */
#define SERIES_X 3000.0
#define ASYM_X 40.0

static int eval_bessel(mpfr_t out, const args_t *A, mpfr_prec_t p) {
  double xd = A->x, nu = A->par[0];
  int kind = A->fn;
  mpfr_t x, nm, a, b, s, c, t;
  mpfr_inits2(p + 32, x, nm, a, b, s, c, t, (mpfr_ptr) 0);
  mpfr_set_d(x, xd, MPFR_RNDN);
  int st = ORACLE_OUT;
  int is_int = nu == nearbyint(nu) && fabs(nu) < 1e9;
  if (!(xd > 0) || !R_FINITE(xd) || !R_FINITE(nu)) goto done;
  switch (kind) {
  case BS_J:
  case BS_Y:
    if (is_int && fabs(nu) <= 100000) {
      long n = (long) fabs(nu);
      if (kind == BS_J) mpfr_jn(t, n, x, MPFR_RNDN);
      else mpfr_yn(t, n, x, MPFR_RNDN);
      if (nu < 0 && n % 2) mpfr_neg(t, t, MPFR_RNDN); /* A&S 9.1.5 */
      st = ORACLE_OK;
      break;
    }
    if (xd >= ASYM_X && bessel_JY_asym(t, kind, nu, x, p + 32) == ORACLE_OK) {
      st = ORACLE_OK;
      break;
    }
    if (xd > SERIES_X) break;
    mpfr_set_d(nm, nu, MPFR_RNDN);
    if (kind == BS_J) {
      st = bessel_series(t, nm, x, -1, p + 32);
      break;
    }
    /* Y_nu = (J_nu cos(nu pi) - J_-nu) / sin(nu pi), A&S 9.1.2 */
    st = bessel_series(a, nm, x, -1, p + 32);
    mpfr_neg(nm, nm, MPFR_RNDN);
    if (st == ORACLE_OK) st = bessel_series(b, nm, x, -1, p + 32);
    if (st != ORACLE_OK) break;
    sincospi_d(s, c, nu, p + 32);
    mpfr_mul(a, a, c, MPFR_RNDN);
    mpfr_sub(a, a, b, MPFR_RNDN);
    mpfr_div(t, a, s, MPFR_RNDN);
    break;
  case BS_I:
    if (is_int) nu = fabs(nu); /* I_-n = I_n */
    if (xd >= ASYM_X && fabs(nu) < 1e4) {
      mpfr_set_d(nm, nu, MPFR_RNDN);
      if (hankel_IK(a, nm, x, -1, p + 32) == ORACLE_OK) {
        /* e^x / sqrt(2 pi x) S, and for nu < 0 A&S 9.6.2's K term,
         * relatively e^-2x, below 2^-ASYM_BITS here only when x is
         * large enough: */
        if (nu < 0 && xd < 0.5 * ASYM_BITS) goto I_series;
        if (nu < 0) {
          /* I_-nu = I_nu + 2/pi sin(nu pi) K_nu; the K term is relative
           * e^-2x, far below 2^-ASYM_BITS: drop it. */
        }
        mpfr_const_pi(b, MPFR_RNDN);
        mpfr_mul(b, b, x, MPFR_RNDN);
        mpfr_mul_2ui(b, b, 1, MPFR_RNDN);
        mpfr_rec_sqrt(b, b, MPFR_RNDN);
        mpfr_mul(t, a, b, MPFR_RNDN);
        if (!A->scaled) {
          mpfr_exp(b, x, MPFR_RNDN);
          mpfr_mul(t, t, b, MPFR_RNDN);
        }
        st = ORACLE_OK;
        break;
      }
    }
  I_series:
    if (xd > SERIES_X * 10) break;
    mpfr_set_d(nm, nu, MPFR_RNDN);
    st = bessel_series(t, nm, x, +1, p + 32);
    if (st == ORACLE_OK && A->scaled) {
      mpfr_neg(b, x, MPFR_RNDN);
      mpfr_exp(b, b, MPFR_RNDN);
      mpfr_mul(t, t, b, MPFR_RNDN);
    }
    break;
  case BS_K:
    nu = fabs(nu); /* K_-nu = K_nu */
    if (xd >= ASYM_X && nu < 1e4) {
      mpfr_set_d(nm, nu, MPFR_RNDN);
      if (hankel_IK(a, nm, x, +1, p + 32) == ORACLE_OK) {
        /* sqrt(pi / (2x)) e^-x S */
        mpfr_const_pi(b, MPFR_RNDN);
        mpfr_div(b, b, x, MPFR_RNDN);
        mpfr_div_2ui(b, b, 1, MPFR_RNDN);
        mpfr_sqrt(b, b, MPFR_RNDN);
        mpfr_mul(t, a, b, MPFR_RNDN);
        if (!A->scaled) {
          mpfr_neg(b, x, MPFR_RNDN);
          mpfr_exp(b, b, MPFR_RNDN);
          mpfr_mul(t, t, b, MPFR_RNDN);
        }
        st = ORACLE_OK;
        break;
      }
    }
    if (xd > SERIES_X / 2) break;
    if (is_int) {
      if (nu > 20000) break;
      st = bessel_K_int(t, (long) nu, x, p + 32);
    } else {
      /* K_nu = pi/2 (I_-nu - I_nu) / sin(nu pi), A&S 9.6.2 */
      mpfr_set_d(nm, nu, MPFR_RNDN);
      st = bessel_series(a, nm, x, +1, p + 32);
      mpfr_neg(nm, nm, MPFR_RNDN);
      if (st == ORACLE_OK) st = bessel_series(b, nm, x, +1, p + 32);
      if (st != ORACLE_OK) break;
      sincospi_d(s, c, nu, p + 32);
      mpfr_sub(a, b, a, MPFR_RNDN);
      mpfr_div(a, a, s, MPFR_RNDN);
      mpfr_const_pi(b, MPFR_RNDN);
      mpfr_mul(a, a, b, MPFR_RNDN);
      mpfr_div_2ui(t, a, 1, MPFR_RNDN);
    }
    if (st == ORACLE_OK && A->scaled) {
      mpfr_exp(b, x, MPFR_RNDN);
      mpfr_mul(t, t, b, MPFR_RNDN);
    }
    break;
  }
  if (st == ORACLE_OK) mpfr_set(out, t, MPFR_RNDN);
done:
  mpfr_clears(x, nm, a, b, s, c, t, (mpfr_ptr) 0);
  return st;
}

static mpfr_prec_t bessel_hint(const args_t *A) {
  double x = A->x;
  if (!(x > 0) || x > SERIES_X * 10) return 0;
  double bits = (A->fn == BS_K ? 3.0 : (A->fn == BS_I ? 0.0 : 1.5)) * x;
  if (A->fn == BS_J || A->fn == BS_Y) {
    double nu = A->par[0];
    if (nu == nearbyint(nu) && fabs(nu) <= 100000) return 0;
    if (x >= ASYM_X) return 0; /* tried first */
  }
  return (mpfr_prec_t) (bits + 64);
}

/* --- Incomplete gamma and beta ---------------------------------------- */

/* The regularized incomplete gamma function of a > 0 at y >= 0, as the
 * log of one tail: *side 0 for P(a, y), 1 for Q(a, y). The series
 * (A&S 6.5.29) for y < a + 1, else Legendre's continued fraction
 * (A&S 6.5.31) by the modified Lentz method. */
static int igamma_log(mpfr_t logd, int *side, const mpfr_t a, const mpfr_t y, mpfr_prec_t p) {
  mpfr_t L, t, s, ak, b, c, d, an, del, tiny;
  mpfr_inits2(p, L, t, s, ak, b, c, d, an, del, tiny, (mpfr_ptr) 0);
  int st = ORACLE_OK;
  if (mpfr_zero_p(y)) {
    *side = 0;
    mpfr_set_inf(logd, -1);
    goto done;
  }
  if (mpfr_inf_p(y)) {
    *side = 1;
    mpfr_set_inf(logd, -1);
    goto done;
  }
  /* L = a log y - y - lgamma(a) */
  mpfr_log(L, y, MPFR_RNDN);
  mpfr_mul(L, L, a, MPFR_RNDN);
  mpfr_sub(L, L, y, MPFR_RNDN);
  lgam(t, a);
  mpfr_sub(L, L, t, MPFR_RNDN);
  mpfr_add_ui(t, a, 1, MPFR_RNDN);
  if (mpfr_cmp(y, t) < 0) {
    /* P = exp(L) / a * sum_k y^k / ((a+1)...(a+k)) */
    *side = 0;
    mpfr_set_ui(s, 1, MPFR_RNDN);
    mpfr_set_ui(t, 1, MPFR_RNDN);
    mpfr_set(ak, a, MPFR_RNDN);
    for (long k = 1;; k++) {
      if (k > MAX_ITER || late()) {
        st = ORACLE_OUT;
        goto done;
      }
      mpfr_add_ui(ak, ak, 1, MPFR_RNDN);
      mpfr_mul(t, t, y, MPFR_RNDN);
      mpfr_div(t, t, ak, MPFR_RNDN);
      mpfr_add(s, s, t, MPFR_RNDN);
      if (mpfr_zero_p(t) || (long) mpfr_get_exp(t) < (long) mpfr_get_exp(s) - (long) p - 4) break;
    }
    mpfr_log(s, s, MPFR_RNDN);
    mpfr_add(L, L, s, MPFR_RNDN);
    mpfr_log(t, a, MPFR_RNDN);
    mpfr_sub(logd, L, t, MPFR_RNDN);
  } else {
    /* Q = exp(L) / (y + 1 - a - 1(1-a)/(y + 3 - a - 2(2-a)/(y + 5 - a - ...))) */
    *side = 1;
    mpfr_set_ui(tiny, 1, MPFR_RNDN);
    mpfr_mul_2si(tiny, tiny, -(long) p * 4, MPFR_RNDN);
    mpfr_add_ui(b, y, 1, MPFR_RNDN);
    mpfr_sub(b, b, a, MPFR_RNDN);
    mpfr_ui_div(c, 1, tiny, MPFR_RNDN);
    mpfr_ui_div(d, 1, b, MPFR_RNDN);
    mpfr_set(s, d, MPFR_RNDN); /* h */
    for (long i = 1;; i++) {
      if (i > MAX_ITER || late()) {
        st = ORACLE_OUT;
        goto done;
      }
      /* an = -i (i - a) */
      mpfr_si_sub(an, i, a, MPFR_RNDN);
      mpfr_mul_si(an, an, -i, MPFR_RNDN);
      mpfr_add_ui(b, b, 2, MPFR_RNDN);
      mpfr_mul(d, d, an, MPFR_RNDN);
      mpfr_add(d, d, b, MPFR_RNDN);
      if (mpfr_cmpabs(d, tiny) < 0) mpfr_set(d, tiny, MPFR_RNDN);
      mpfr_div(t, an, c, MPFR_RNDN);
      mpfr_add(c, b, t, MPFR_RNDN);
      if (mpfr_cmpabs(c, tiny) < 0) mpfr_set(c, tiny, MPFR_RNDN);
      mpfr_ui_div(d, 1, d, MPFR_RNDN);
      mpfr_mul(del, d, c, MPFR_RNDN);
      mpfr_mul(s, s, del, MPFR_RNDN);
      mpfr_sub_ui(t, del, 1, MPFR_RNDN);
      if (mpfr_zero_p(t) || (long) mpfr_get_exp(t) < -(long) p - 4) break;
    }
    mpfr_log(s, s, MPFR_RNDN);
    mpfr_add(logd, L, s, MPFR_RNDN);
  }
done:
  mpfr_clears(L, t, s, ak, b, c, d, an, del, tiny, (mpfr_ptr) 0);
  return st;
}

/* The continued fraction of I_x(a, b) (A&S 26.5.8), by the modified
 * Lentz method: h with I_x(a, b) = x^a y^b / (a B(a, b)) h. */
static int betacf(mpfr_t h, const mpfr_t a, const mpfr_t b, const mpfr_t x, mpfr_prec_t p) {
  mpfr_t qab, qap, qam, c, d, aa, t, u, del, tiny;
  mpfr_inits2(p, qab, qap, qam, c, d, aa, t, u, del, tiny, (mpfr_ptr) 0);
  int st = ORACLE_OK;
  mpfr_set_ui(tiny, 1, MPFR_RNDN);
  mpfr_mul_2si(tiny, tiny, -(long) p * 4, MPFR_RNDN);
  mpfr_add(qab, a, b, MPFR_RNDN);
  mpfr_add_ui(qap, a, 1, MPFR_RNDN);
  mpfr_sub_ui(qam, a, 1, MPFR_RNDN);
  mpfr_set_ui(c, 1, MPFR_RNDN);
  /* d = 1 / (1 - qab x / qap) */
  mpfr_mul(d, qab, x, MPFR_RNDN);
  mpfr_div(d, d, qap, MPFR_RNDN);
  mpfr_ui_sub(d, 1, d, MPFR_RNDN);
  if (mpfr_cmpabs(d, tiny) < 0) mpfr_set(d, tiny, MPFR_RNDN);
  mpfr_ui_div(d, 1, d, MPFR_RNDN);
  mpfr_set(h, d, MPFR_RNDN);
  for (long m = 1;; m++) {
    if (m > MAX_ITER || late()) {
      st = ORACLE_OUT;
      break;
    }
    long m2 = 2 * m;
    /* aa = m (b - m) x / ((qam + m2)(a + m2)) */
    mpfr_sub_si(aa, b, m, MPFR_RNDN);
    mpfr_mul_si(aa, aa, m, MPFR_RNDN);
    mpfr_mul(aa, aa, x, MPFR_RNDN);
    mpfr_add_si(t, qam, m2, MPFR_RNDN);
    mpfr_add_si(u, a, m2, MPFR_RNDN);
    mpfr_mul(t, t, u, MPFR_RNDN);
    mpfr_div(aa, aa, t, MPFR_RNDN);
    mpfr_mul(d, d, aa, MPFR_RNDN);
    mpfr_add_ui(d, d, 1, MPFR_RNDN);
    if (mpfr_cmpabs(d, tiny) < 0) mpfr_set(d, tiny, MPFR_RNDN);
    mpfr_div(t, aa, c, MPFR_RNDN);
    mpfr_add_ui(c, t, 1, MPFR_RNDN);
    if (mpfr_cmpabs(c, tiny) < 0) mpfr_set(c, tiny, MPFR_RNDN);
    mpfr_ui_div(d, 1, d, MPFR_RNDN);
    mpfr_mul(h, h, d, MPFR_RNDN);
    mpfr_mul(h, h, c, MPFR_RNDN);
    /* aa = -(a + m)(qab + m) x / ((a + m2)(qap + m2)) */
    mpfr_add_si(aa, a, m, MPFR_RNDN);
    mpfr_add_si(t, qab, m, MPFR_RNDN);
    mpfr_mul(aa, aa, t, MPFR_RNDN);
    mpfr_mul(aa, aa, x, MPFR_RNDN);
    mpfr_neg(aa, aa, MPFR_RNDN);
    mpfr_add_si(t, a, m2, MPFR_RNDN);
    mpfr_add_si(u, qap, m2, MPFR_RNDN);
    mpfr_mul(t, t, u, MPFR_RNDN);
    mpfr_div(aa, aa, t, MPFR_RNDN);
    mpfr_mul(d, d, aa, MPFR_RNDN);
    mpfr_add_ui(d, d, 1, MPFR_RNDN);
    if (mpfr_cmpabs(d, tiny) < 0) mpfr_set(d, tiny, MPFR_RNDN);
    mpfr_div(t, aa, c, MPFR_RNDN);
    mpfr_add_ui(c, t, 1, MPFR_RNDN);
    if (mpfr_cmpabs(c, tiny) < 0) mpfr_set(c, tiny, MPFR_RNDN);
    mpfr_ui_div(d, 1, d, MPFR_RNDN);
    mpfr_mul(del, d, c, MPFR_RNDN);
    mpfr_mul(h, h, del, MPFR_RNDN);
    mpfr_sub_ui(t, del, 1, MPFR_RNDN);
    if (mpfr_zero_p(t) || (long) mpfr_get_exp(t) < -(long) p - 4) break;
  }
  mpfr_clears(qab, qap, qam, c, d, aa, t, u, del, tiny, (mpfr_ptr) 0);
  return st;
}

/* I_x(a, b) for a, b > 0, with y = 1 - x given separately so that
 * neither loses precision, as the log of one tail: *side 0 for I_x(a,
 * b), 1 for 1 - I_x(a, b) = I_y(b, a). */
static int ibeta_log(mpfr_t logd, int *side, const mpfr_t a, const mpfr_t b, const mpfr_t x,
                     const mpfr_t y, mpfr_prec_t p) {
  mpfr_t front, t, h;
  mpfr_inits2(p, front, t, h, (mpfr_ptr) 0);
  int st = ORACLE_OK;
  if (mpfr_zero_p(x)) {
    *side = 0;
    mpfr_set_inf(logd, -1);
    goto done;
  }
  if (mpfr_zero_p(y)) {
    *side = 1;
    mpfr_set_inf(logd, -1);
    goto done;
  }
  /* front = a log x + b log y - lbeta(a, b) */
  mpfr_log(front, x, MPFR_RNDN);
  mpfr_mul(front, front, a, MPFR_RNDN);
  mpfr_log(t, y, MPFR_RNDN);
  mpfr_mul(t, t, b, MPFR_RNDN);
  mpfr_add(front, front, t, MPFR_RNDN);
  lbeta_mp(t, a, b);
  mpfr_sub(front, front, t, MPFR_RNDN);
  /* x < (a + 1) / (a + b + 2) */
  mpfr_add(t, a, b, MPFR_RNDN);
  mpfr_add_ui(t, t, 2, MPFR_RNDN);
  mpfr_mul(t, t, x, MPFR_RNDN);
  mpfr_sub_ui(t, t, 1, MPFR_RNDN);
  if (mpfr_cmp(t, a) < 0) {
    *side = 0;
    st = betacf(h, a, b, x, p);
    mpfr_log(h, h, MPFR_RNDN);
    mpfr_add(front, front, h, MPFR_RNDN);
    mpfr_log(t, a, MPFR_RNDN);
  } else {
    *side = 1;
    st = betacf(h, b, a, y, p);
    mpfr_log(h, h, MPFR_RNDN);
    mpfr_add(front, front, h, MPFR_RNDN);
    mpfr_log(t, b, MPFR_RNDN);
  }
  mpfr_sub(logd, front, t, MPFR_RNDN);
done:
  mpfr_clears(front, t, h, (mpfr_ptr) 0);
  return st;
}

/* --- Distributions ---------------------------------------------------- */

enum {
  D_NORM, D_LNORM, D_GAMMA, D_CHISQ, D_BETA, D_T, D_F, D_EXP, D_WEIBULL, D_LOGIS,
  D_CAUCHY, D_UNIF, D_BINOM, D_POIS, D_NBINOM, D_NBINOM_MU, D_GEOM, D_HYPER, D_NDIST
};
static const char *dist_names[D_NDIST] = {
  "norm", "lnorm", "gamma", "chisq", "beta", "t", "f", "exp", "weibull", "logis",
  "cauchy", "unif", "binom", "pois", "nbinom", "nbinom_mu", "geom", "hyper"
};
enum { W_D, W_P };

/* log(erfc(t)) for t >= 0; the asymptotic series (A&S 7.1.23) past 1e3,
 * where its terms fall by 1e-6 or more each. */
static void log_erfc(mpfr_t rop, const mpfr_t t, mpfr_prec_t p) {
  mpfr_t u, s, c, t2;
  mpfr_inits2(p, u, s, c, t2, (mpfr_ptr) 0);
  if (mpfr_cmp_ui(t, 1000) < 0) {
    mpfr_erfc(u, t, MPFR_RNDN);
    mpfr_log(rop, u, MPFR_RNDN);
  } else {
    /* erfc(t) = exp(-t^2) / (t sqrt(pi)) (1 + sum_k (-1)^k (2k-1)!! / (2t^2)^k) */
    mpfr_sqr(t2, t, MPFR_RNDN);
    mpfr_mul_2ui(t2, t2, 1, MPFR_RNDN);
    mpfr_set_ui(s, 1, MPFR_RNDN);
    mpfr_set_ui(c, 1, MPFR_RNDN);
    for (long k = 1; k < 100000; k++) {
      mpfr_mul_si(c, c, -(2 * k - 1), MPFR_RNDN);
      mpfr_div(c, c, t2, MPFR_RNDN);
      mpfr_add(s, s, c, MPFR_RNDN);
      if ((long) mpfr_get_exp(c) < -(long) p - 8) break;
    }
    mpfr_log(s, s, MPFR_RNDN);
    mpfr_const_pi(u, MPFR_RNDN);
    mpfr_sqrt(u, u, MPFR_RNDN);
    mpfr_mul(u, u, t, MPFR_RNDN);
    mpfr_log(u, u, MPFR_RNDN);
    mpfr_sqr(c, t, MPFR_RNDN);
    mpfr_neg(rop, c, MPFR_RNDN);
    mpfr_sub(rop, rop, u, MPFR_RNDN);
    mpfr_add(rop, rop, s, MPFR_RNDN);
  }
  mpfr_clears(u, s, c, t2, (mpfr_ptr) 0);
}

/* log lchoose(n, k) for integers 0 <= k <= n */
static void lchoose_mp(mpfr_t rop, const mpfr_t n, const mpfr_t k) {
  mpfr_prec_t p = mpfr_get_prec(rop);
  mpfr_t a, t;
  mpfr_init2(a, p + 2200);
  mpfr_init2(t, p);
  mpfr_add_ui(a, n, 1, MPFR_RNDN);
  lgam(rop, a);
  mpfr_add_ui(a, k, 1, MPFR_RNDN);
  lgam(t, a);
  mpfr_sub(rop, rop, t, MPFR_RNDN);
  mpfr_sub(a, n, k, MPFR_RNDN);
  mpfr_add_ui(a, a, 1, MPFR_RNDN);
  lgam(t, a);
  mpfr_sub(rop, rop, t, MPFR_RNDN);
  mpfr_clear(a);
  mpfr_clear(t);
}

/* The log density, for x inside the support and regular parameters
 * (the harness checks the rest against the definitions). */
static int log_density(mpfr_t rop, const args_t *A, mpfr_prec_t p) {
  mpfr_t x, a, b, c, z, t, u;
  mpfr_inits2(p, a, b, c, z, t, u, (mpfr_ptr) 0);
  mpfr_init2(x, 64);
  mpfr_set_d(x, A->x, MPFR_RNDN);
  mpfr_set_d(a, A->par[0], MPFR_RNDN);
  mpfr_set_d(b, A->par[1], MPFR_RNDN);
  mpfr_set_d(c, A->par[2], MPFR_RNDN);
  int st = ORACLE_OK;
  switch (A->dist) {
  case D_NORM:
  case D_LNORM:
    /* -z^2/2 - log(sigma sqrt(2 pi)) [- log x] */
    if (A->dist == D_LNORM) {
      mpfr_log(t, x, MPFR_RNDN);
      mpfr_sub(z, t, a, MPFR_RNDN);
    } else {
      mpfr_sub(z, x, a, MPFR_RNDN);
    }
    mpfr_div(z, z, b, MPFR_RNDN);
    mpfr_sqr(z, z, MPFR_RNDN);
    mpfr_div_2ui(z, z, 1, MPFR_RNDN);
    mpfr_const_pi(t, MPFR_RNDN);
    mpfr_mul_2ui(t, t, 1, MPFR_RNDN);
    mpfr_sqrt(t, t, MPFR_RNDN);
    mpfr_mul(t, t, b, MPFR_RNDN);
    if (A->dist == D_LNORM) mpfr_mul(t, t, x, MPFR_RNDN);
    mpfr_log(t, t, MPFR_RNDN);
    mpfr_add(rop, z, t, MPFR_RNDN);
    mpfr_neg(rop, rop, MPFR_RNDN);
    break;
  case D_CHISQ:
    mpfr_div_2ui(a, a, 1, MPFR_RNDN);
    mpfr_set_ui(b, 2, MPFR_RNDN);
    /* fall through */
  case D_GAMMA:
    /* (a-1) log y - y - lgamma(a) - log(scale), y = x / scale */
    mpfr_div(z, x, b, MPFR_RNDN);
    mpfr_log(t, z, MPFR_RNDN);
    mpfr_sub_ui(u, a, 1, MPFR_RNDN);
    mpfr_mul(t, t, u, MPFR_RNDN);
    mpfr_sub(t, t, z, MPFR_RNDN);
    lgam(u, a);
    mpfr_sub(t, t, u, MPFR_RNDN);
    mpfr_log(u, b, MPFR_RNDN);
    mpfr_sub(rop, t, u, MPFR_RNDN);
    break;
  case D_BETA:
    /* (a-1) log x + (b-1) log1p(-x) - lbeta(a, b) */
    mpfr_log(t, x, MPFR_RNDN);
    mpfr_sub_ui(u, a, 1, MPFR_RNDN);
    mpfr_mul(t, t, u, MPFR_RNDN);
    mpfr_neg(z, x, MPFR_RNDN);
    mpfr_log1p(z, z, MPFR_RNDN);
    mpfr_sub_ui(u, b, 1, MPFR_RNDN);
    mpfr_mul(z, z, u, MPFR_RNDN);
    mpfr_add(t, t, z, MPFR_RNDN);
    lbeta_mp(u, a, b);
    mpfr_sub(rop, t, u, MPFR_RNDN);
    break;
  case D_T: {
    /* lgamma((n+1)/2) - lgamma(n/2) - log(n pi)/2 - (n+1)/2 log1p(t^2/n) */
    mpfr_t h;
    mpfr_init2(h, p + 64);
    mpfr_add_ui(h, a, 1, MPFR_RNDN);
    mpfr_div_2ui(h, h, 1, MPFR_RNDN);
    lgam(t, h);
    mpfr_div_2ui(h, a, 1, MPFR_RNDN);
    lgam(u, h);
    mpfr_sub(t, t, u, MPFR_RNDN);
    mpfr_const_pi(u, MPFR_RNDN);
    mpfr_mul(u, u, a, MPFR_RNDN);
    mpfr_log(u, u, MPFR_RNDN);
    mpfr_div_2ui(u, u, 1, MPFR_RNDN);
    mpfr_sub(t, t, u, MPFR_RNDN);
    mpfr_sqr(z, x, MPFR_RNDN);
    mpfr_div(z, z, a, MPFR_RNDN);
    mpfr_log1p(z, z, MPFR_RNDN);
    mpfr_add_ui(u, a, 1, MPFR_RNDN);
    mpfr_div_2ui(u, u, 1, MPFR_RNDN);
    mpfr_mul(z, z, u, MPFR_RNDN);
    mpfr_sub(rop, t, z, MPFR_RNDN);
    mpfr_clear(h);
    break;
  }
  case D_F: {
    /* d1/2 log d1 + d2/2 log d2 + (d1/2 - 1) log x - (d1+d2)/2 log(d1 x + d2) - lbeta(d1/2, d2/2) */
    mpfr_t h1, h2;
    mpfr_inits2(p + 64, h1, h2, (mpfr_ptr) 0);
    mpfr_log(t, a, MPFR_RNDN);
    mpfr_mul(t, t, a, MPFR_RNDN);
    mpfr_log(u, b, MPFR_RNDN);
    mpfr_mul(u, u, b, MPFR_RNDN);
    mpfr_add(t, t, u, MPFR_RNDN);
    mpfr_div_2ui(t, t, 1, MPFR_RNDN);
    mpfr_log(u, x, MPFR_RNDN);
    mpfr_div_2ui(z, a, 1, MPFR_RNDN);
    mpfr_sub_ui(z, z, 1, MPFR_RNDN);
    mpfr_mul(u, u, z, MPFR_RNDN);
    mpfr_add(t, t, u, MPFR_RNDN);
    mpfr_mul(u, a, x, MPFR_RNDN);
    mpfr_add(u, u, b, MPFR_RNDN);
    mpfr_log(u, u, MPFR_RNDN);
    mpfr_add(z, a, b, MPFR_RNDN);
    mpfr_div_2ui(z, z, 1, MPFR_RNDN);
    mpfr_mul(u, u, z, MPFR_RNDN);
    mpfr_sub(t, t, u, MPFR_RNDN);
    mpfr_div_2ui(h1, a, 1, MPFR_RNDN);
    mpfr_div_2ui(h2, b, 1, MPFR_RNDN);
    lbeta_mp(u, h1, h2);
    mpfr_sub(rop, t, u, MPFR_RNDN);
    mpfr_clears(h1, h2, (mpfr_ptr) 0);
    break;
  }
  case D_EXP:
    /* log(rate) - rate x */
    mpfr_mul(t, a, x, MPFR_RNDN);
    mpfr_log(u, a, MPFR_RNDN);
    mpfr_sub(rop, u, t, MPFR_RNDN);
    break;
  case D_WEIBULL:
    /* log(shape/scale) + (shape-1) log(x/scale) - (x/scale)^shape */
    mpfr_div(z, x, b, MPFR_RNDN);
    mpfr_log(t, z, MPFR_RNDN);
    mpfr_sub_ui(u, a, 1, MPFR_RNDN);
    mpfr_mul(t, t, u, MPFR_RNDN);
    mpfr_pow(u, z, a, MPFR_RNDN);
    mpfr_sub(t, t, u, MPFR_RNDN);
    mpfr_div(u, a, b, MPFR_RNDN);
    mpfr_log(u, u, MPFR_RNDN);
    mpfr_add(rop, t, u, MPFR_RNDN);
    break;
  case D_LOGIS:
    /* -|z| - 2 log1p(exp(-|z|)) - log(scale) */
    mpfr_sub(z, x, a, MPFR_RNDN);
    mpfr_div(z, z, b, MPFR_RNDN);
    mpfr_abs(z, z, MPFR_RNDN);
    mpfr_neg(t, z, MPFR_RNDN);
    mpfr_exp(t, t, MPFR_RNDN);
    mpfr_log1p(t, t, MPFR_RNDN);
    mpfr_mul_2ui(t, t, 1, MPFR_RNDN);
    mpfr_add(t, t, z, MPFR_RNDN);
    mpfr_log(u, b, MPFR_RNDN);
    mpfr_add(rop, t, u, MPFR_RNDN);
    mpfr_neg(rop, rop, MPFR_RNDN);
    break;
  case D_CAUCHY:
    /* -log(pi scale (1 + z^2)) */
    mpfr_sub(z, x, a, MPFR_RNDN);
    mpfr_div(z, z, b, MPFR_RNDN);
    mpfr_sqr(z, z, MPFR_RNDN);
    mpfr_log1p(z, z, MPFR_RNDN);
    mpfr_const_pi(t, MPFR_RNDN);
    mpfr_mul(t, t, b, MPFR_RNDN);
    mpfr_log(t, t, MPFR_RNDN);
    mpfr_add(rop, z, t, MPFR_RNDN);
    mpfr_neg(rop, rop, MPFR_RNDN);
    break;
  case D_UNIF:
    mpfr_sub(t, b, a, MPFR_RNDN);
    mpfr_log(t, t, MPFR_RNDN);
    mpfr_neg(rop, t, MPFR_RNDN);
    break;
  case D_BINOM:
    /* lchoose(n, k) + k log p + (n - k) log1p(-p) */
    mpfr_sub(z, a, x, MPFR_RNDN);
    lchoose_mp(t, a, x);
    mpfr_log(u, b, MPFR_RNDN);
    mpfr_mul(u, u, x, MPFR_RNDN);
    mpfr_add(t, t, u, MPFR_RNDN);
    mpfr_neg(u, b, MPFR_RNDN);
    mpfr_log1p(u, u, MPFR_RNDN);
    mpfr_mul(u, u, z, MPFR_RNDN);
    mpfr_add(rop, t, u, MPFR_RNDN);
    break;
  case D_POIS:
    /* k log lambda - lambda - lgamma(k + 1) */
    mpfr_log(t, a, MPFR_RNDN);
    mpfr_mul(t, t, x, MPFR_RNDN);
    mpfr_sub(t, t, a, MPFR_RNDN);
    mpfr_add_ui(z, x, 1, MPFR_RNDN);
    lgam(u, z);
    mpfr_sub(rop, t, u, MPFR_RNDN);
    break;
  case D_NBINOM_MU:
    /* prob = size / (size + mu); use log prob and log(1 - prob) directly */
  case D_NBINOM: {
    /* lgamma(k + size) - lgamma(size) - lgamma(k + 1) + size log p + k log(1 - p) */
    mpfr_t lp, lq, s;
    mpfr_inits2(p, lp, lq, (mpfr_ptr) 0);
    mpfr_init2(s, p + 2200);
    if (A->dist == D_NBINOM) {
      mpfr_log(lp, b, MPFR_RNDN);
      mpfr_neg(lq, b, MPFR_RNDN);
      mpfr_log1p(lq, lq, MPFR_RNDN);
    } else {
      mpfr_add(s, a, b, MPFR_RNDN);
      mpfr_log(t, s, MPFR_RNDN);
      mpfr_log(lp, a, MPFR_RNDN);
      mpfr_sub(lp, lp, t, MPFR_RNDN);
      mpfr_log(lq, b, MPFR_RNDN);
      mpfr_sub(lq, lq, t, MPFR_RNDN);
    }
    mpfr_add(s, x, a, MPFR_RNDN);
    lgam(t, s);
    lgam(u, a);
    mpfr_sub(t, t, u, MPFR_RNDN);
    mpfr_add_ui(s, x, 1, MPFR_RNDN);
    lgam(u, s);
    mpfr_sub(t, t, u, MPFR_RNDN);
    mpfr_mul(lp, lp, a, MPFR_RNDN);
    mpfr_add(t, t, lp, MPFR_RNDN);
    mpfr_mul(lq, lq, x, MPFR_RNDN);
    mpfr_add(rop, t, lq, MPFR_RNDN);
    mpfr_clears(lp, lq, s, (mpfr_ptr) 0);
    break;
  }
  case D_GEOM:
    /* log p + k log1p(-p) */
    mpfr_neg(t, a, MPFR_RNDN);
    mpfr_log1p(t, t, MPFR_RNDN);
    mpfr_mul(t, t, x, MPFR_RNDN);
    mpfr_log(u, a, MPFR_RNDN);
    mpfr_add(rop, t, u, MPFR_RNDN);
    break;
  case D_HYPER:
    /* lchoose(m, k) + lchoose(n, kk - k) - lchoose(m + n, kk) */
    lchoose_mp(t, a, x);
    mpfr_sub(z, c, x, MPFR_RNDN);
    lchoose_mp(u, b, z);
    mpfr_add(t, t, u, MPFR_RNDN);
    mpfr_add(z, a, b, MPFR_RNDN);
    lchoose_mp(u, z, c);
    mpfr_sub(rop, t, u, MPFR_RNDN);
    break;
  default: st = ORACLE_OUT;
  }
  mpfr_clears(x, a, b, c, z, t, u, (mpfr_ptr) 0);
  return st;
}

/* The log of one tail at x: *side 0 lower, 1 upper. For x inside the
 * support and regular parameters. */
static int log_tail(mpfr_t logd, int *side, const args_t *A, double xd, mpfr_prec_t p) {
  mpfr_t x, a, b, c, z, t, u, w, y;
  mpfr_inits2(p, a, b, c, z, t, u, w, y, (mpfr_ptr) 0);
  mpfr_init2(x, 64);
  mpfr_set_d(x, xd, MPFR_RNDN);
  mpfr_set_d(a, A->par[0], MPFR_RNDN);
  mpfr_set_d(b, A->par[1], MPFR_RNDN);
  mpfr_set_d(c, A->par[2], MPFR_RNDN);
  int st = ORACLE_OK;
  switch (A->dist) {
  case D_NORM:
  case D_LNORM:
    if (A->dist == D_LNORM) {
      mpfr_log(t, x, MPFR_RNDN);
      mpfr_sub(z, t, a, MPFR_RNDN);
    } else {
      mpfr_sub(z, x, a, MPFR_RNDN);
    }
    mpfr_div(z, z, b, MPFR_RNDN);
    /* the tail away from the centre: erfc(|z|/sqrt 2) / 2 */
    *side = mpfr_sgn(z) < 0 ? 0 : 1;
    mpfr_abs(z, z, MPFR_RNDN);
    mpfr_sqrt_ui(t, 2, MPFR_RNDN);
    mpfr_div(z, z, t, MPFR_RNDN);
    log_erfc(t, z, p);
    mpfr_const_log2(u, MPFR_RNDN);
    mpfr_sub(logd, t, u, MPFR_RNDN);
    break;
  case D_CHISQ:
    mpfr_div_2ui(a, a, 1, MPFR_RNDN);
    mpfr_set_ui(b, 2, MPFR_RNDN);
    /* fall through */
  case D_GAMMA:
    mpfr_div(z, x, b, MPFR_RNDN);
    st = igamma_log(logd, side, a, z, p);
    break;
  case D_BETA:
    mpfr_ui_sub(y, 1, x, MPFR_RNDN); /* exact at p >= 1100 or so; else rounded */
    {
      mpfr_t yy;
      mpfr_init2(yy, 1200);
      mpfr_ui_sub(yy, 1, x, MPFR_RNDN); /* exact */
      st = ibeta_log(logd, side, a, b, x, yy, p);
      mpfr_clear(yy);
    }
    break;
  case D_T: {
    /* the tail away from 0: I_w(n/2, 1/2) / 2, w = n / (n + t^2) */
    int s2;
    mpfr_sqr(t, x, MPFR_RNDN);
    mpfr_add(u, a, t, MPFR_RNDN);
    mpfr_div(w, a, u, MPFR_RNDN);
    mpfr_div(y, t, u, MPFR_RNDN);
    mpfr_div_2ui(z, a, 1, MPFR_RNDN);
    mpfr_set_d(c, 0.5, MPFR_RNDN);
    if (mpfr_zero_p(x)) {
      mpfr_const_log2(logd, MPFR_RNDN);
      mpfr_neg(logd, logd, MPFR_RNDN);
      *side = 0;
      break;
    }
    st = ibeta_log(t, &s2, z, c, w, y, p);
    if (s2 == 0) {
      mpfr_set(u, t, MPFR_RNDN);
    } else {
      /* log(1 - exp(t)) */
      mpfr_expm1(u, t, MPFR_RNDN);
      mpfr_neg(u, u, MPFR_RNDN);
      mpfr_log(u, u, MPFR_RNDN);
    }
    mpfr_const_log2(t, MPFR_RNDN);
    mpfr_sub(logd, u, t, MPFR_RNDN);
    *side = mpfr_sgn(x) < 0 ? 0 : 1;
    break;
  }
  case D_F:
    /* I_w(d1/2, d2/2), w = d1 x / (d1 x + d2), y = d2 / (d1 x + d2) */
    mpfr_mul(t, a, x, MPFR_RNDN);
    mpfr_add(u, t, b, MPFR_RNDN);
    mpfr_div(w, t, u, MPFR_RNDN);
    mpfr_div(y, b, u, MPFR_RNDN);
    mpfr_div_2ui(z, a, 1, MPFR_RNDN);
    mpfr_div_2ui(c, b, 1, MPFR_RNDN);
    st = ibeta_log(logd, side, z, c, w, y, p);
    break;
  case D_EXP:
    mpfr_mul(t, a, x, MPFR_RNDN);
    mpfr_neg(logd, t, MPFR_RNDN);
    *side = 1;
    break;
  case D_WEIBULL:
    mpfr_div(z, x, b, MPFR_RNDN);
    mpfr_pow(t, z, a, MPFR_RNDN);
    mpfr_neg(logd, t, MPFR_RNDN);
    *side = 1;
    break;
  case D_LOGIS:
    /* the tail away from the centre: -(|z| + log1p(exp(-|z|))) */
    mpfr_sub(z, x, a, MPFR_RNDN);
    mpfr_div(z, z, b, MPFR_RNDN);
    *side = mpfr_sgn(z) < 0 ? 0 : 1;
    mpfr_abs(z, z, MPFR_RNDN);
    mpfr_neg(t, z, MPFR_RNDN);
    mpfr_exp(t, t, MPFR_RNDN);
    mpfr_log1p(t, t, MPFR_RNDN);
    mpfr_add(t, t, z, MPFR_RNDN);
    mpfr_neg(logd, t, MPFR_RNDN);
    break;
  case D_CAUCHY:
    /* the tail away from the centre: atan2(1, |z|) / pi */
    mpfr_sub(z, x, a, MPFR_RNDN);
    mpfr_div(z, z, b, MPFR_RNDN);
    *side = mpfr_sgn(z) < 0 ? 0 : 1;
    mpfr_abs(z, z, MPFR_RNDN);
    mpfr_set_ui(u, 1, MPFR_RNDN);
    mpfr_atan2(t, u, z, MPFR_RNDN);
    mpfr_const_pi(u, MPFR_RNDN);
    mpfr_div(t, t, u, MPFR_RNDN);
    mpfr_log(logd, t, MPFR_RNDN);
    break;
  case D_UNIF:
    /* the smaller of (x - a) / (b - a) and (b - x) / (b - a) */
    mpfr_sub(u, b, a, MPFR_RNDN);
    mpfr_sub(z, x, a, MPFR_RNDN);
    mpfr_sub(t, b, x, MPFR_RNDN);
    if (mpfr_cmp(z, t) <= 0) {
      *side = 0;
      mpfr_div(z, z, u, MPFR_RNDN);
    } else {
      *side = 1;
      mpfr_div(z, t, u, MPFR_RNDN);
    }
    mpfr_log(logd, z, MPFR_RNDN);
    break;
  case D_BINOM:
    /* P(X <= k) = I_(1-p)(n - k, k + 1) */
    {
      mpfr_t q;
      mpfr_init2(q, 1200);
      mpfr_ui_sub(q, 1, b, MPFR_RNDN);
      mpfr_sub(z, a, x, MPFR_RNDN);
      mpfr_add_ui(t, x, 1, MPFR_RNDN);
      st = ibeta_log(logd, side, z, t, q, b, p);
      mpfr_clear(q);
    }
    break;
  case D_POIS:
    /* P(X <= k) = Q(k + 1, lambda) */
    mpfr_add_ui(t, x, 1, MPFR_RNDN);
    st = igamma_log(logd, side, t, a, p);
    *side = 1 - *side;
    break;
  case D_NBINOM:
  case D_NBINOM_MU:
    /* P(X <= k) = I_p(size, k + 1) */
    if (A->dist == D_NBINOM) {
      mpfr_set(w, b, MPFR_RNDN);
      mpfr_t q;
      mpfr_init2(q, 1200);
      mpfr_ui_sub(q, 1, b, MPFR_RNDN);
      mpfr_add_ui(t, x, 1, MPFR_RNDN);
      st = ibeta_log(logd, side, a, t, w, q, p);
      mpfr_clear(q);
    } else {
      mpfr_add(u, a, b, MPFR_RNDN);
      mpfr_div(w, a, u, MPFR_RNDN);
      mpfr_div(y, b, u, MPFR_RNDN);
      mpfr_add_ui(t, x, 1, MPFR_RNDN);
      st = ibeta_log(logd, side, a, t, w, y, p);
    }
    break;
  case D_GEOM:
    /* P(X > k) = (1 - p)^(k + 1) */
    mpfr_neg(t, a, MPFR_RNDN);
    mpfr_log1p(t, t, MPFR_RNDN);
    mpfr_add_ui(u, x, 1, MPFR_RNDN);
    mpfr_mul(logd, t, u, MPFR_RNDN);
    *side = 1;
    break;
  case D_HYPER: {
    /* direct sums of the terms; m = a, n = b, k = c draws */
    double m = A->par[0], n = A->par[1], kk = A->par[2];
    double lo = fmax(0, kk - n), hi = fmin(kk, m), k = floor(xd);
    if (hi - lo > 2e6) {
      st = ORACLE_OUT;
      break;
    }
    /* the smaller side by count, summed from its mode-side end */
    mpfr_t sum, term, jj;
    mpfr_inits2(p, sum, term, jj, (mpfr_ptr) 0);
    double j0, j1;
    if (k - lo <= hi - k - 1) {
      *side = 0;
      j0 = lo;
      j1 = k;
    } else {
      *side = 1;
      j0 = k + 1;
      j1 = hi;
    }
    args_t B = *A;
    B.x = j0;
    log_density(term, &B, p);
    mpfr_exp(term, term, MPFR_RNDN);
    mpfr_set(sum, term, MPFR_RNDN);
    for (double j = j0; j < j1; j++) {
      /* d(j+1)/d(j) = (m - j)(kk - j) / ((j + 1)(n - kk + j + 1)) */
      mpfr_mul_d(term, term, m - j, MPFR_RNDN);
      mpfr_mul_d(term, term, kk - j, MPFR_RNDN);
      mpfr_div_d(term, term, j + 1, MPFR_RNDN);
      mpfr_div_d(term, term, n - kk + j + 1, MPFR_RNDN);
      mpfr_add(sum, sum, term, MPFR_RNDN);
    }
    mpfr_log(logd, sum, MPFR_RNDN);
    mpfr_clears(sum, term, jj, (mpfr_ptr) 0);
    break;
  }
  default: st = ORACLE_OUT;
  }
  mpfr_clears(x, a, b, c, z, t, u, w, y, (mpfr_ptr) 0);
  return st;
}

/* The requested tail and scale from one tail's log. */
static void from_tail(mpfr_t rop, const mpfr_t logd, int side, int lower, int logp) {
  int want = lower ? 0 : 1;
  if (want == side) {
    if (logp) mpfr_set(rop, logd, MPFR_RNDN);
    else mpfr_exp(rop, logd, MPFR_RNDN);
  } else {
    mpfr_t t;
    mpfr_init2(t, mpfr_get_prec(rop) + 16);
    if (logp) {
      /* log(1 - exp(logd)): log(-expm1(logd)) near 0, where exp(logd)
       * rounds to 1 at any working precision, else log1p(-exp(logd))
       * (Maechler, "Accurately computing log(1 - exp(-|a|))", 2012) */
      if (mpfr_cmp_d(logd, -0.693) > 0) {
        mpfr_expm1(t, logd, MPFR_RNDN);
        mpfr_neg(t, t, MPFR_RNDN);
        mpfr_log(rop, t, MPFR_RNDN);
      } else {
        mpfr_exp(t, logd, MPFR_RNDN);
        mpfr_neg(t, t, MPFR_RNDN);
        mpfr_log1p(rop, t, MPFR_RNDN);
      }
    } else {
      mpfr_expm1(t, logd, MPFR_RNDN);
      mpfr_neg(rop, t, MPFR_RNDN);
    }
    mpfr_clear(t);
  }
}

static int eval_dist(mpfr_t out, const args_t *A, mpfr_prec_t p) {
  mpfr_t t;
  mpfr_init2(t, p + 32);
  int st, side = 0;
  if (A->fn == W_D) {
    st = log_density(t, A, p + 32);
    if (st == ORACLE_OK) {
      if (A->logp) mpfr_set(out, t, MPFR_RNDN);
      else mpfr_exp(out, t, MPFR_RNDN);
    }
  } else {
    st = log_tail(t, &side, A, A->x, p + 32);
    if (st == ORACLE_OK) {
      mpfr_set_prec(out, p);
      from_tail(out, t, side, A->lower, A->logp);
    }
  }
  mpfr_clear(t);
  if (st == ORACLE_OK && (mpfr_overflow_p() || mpfr_underflow_p())) {
    /* only the precision MPFR's exponent allows: enough when the
     * double result is 0 or infinite anyway */
    double d = mpfr_get_d(out, MPFR_RNDN);
    if (d != 0 && !isinf(d)) st = ORACLE_OUT;
    mpfr_clear_flags();
  }
  return st;
}

/* --- Entry points ------------------------------------------------------ */

static int lookup(const char *s, const char **names, int n) {
  for (int i = 0; i < n; i++)
    if (!strcmp(s, names[i])) return i;
  error("unknown name '%s'", s);
  return -1;
}

static const char *special_names[] = {"gamma", "lgamma", "beta", "lbeta", "log1p", "expm1", "digamma"};
static const char *bessel_names[] = {"J", "Y", "I", "K"};

/* c(reference, ulps, precision, mixed) or NA where the oracle cannot
 * say. mixed (above) is computed only when |ulps| > mixed_from, as it
 * costs two evaluations per perturbed input; otherwise it is ulps. */
static SEXP result(int st, const mpfr_t v, double r, evalfn f, const args_t *A, int mask,
                   mpfr_prec_t hint, double mixed_from) {
  SEXP out = PROTECT(allocVector(REALSXP, 4));
  for (int i = 0; i < 4; i++) REAL(out)[i] = NA_REAL;
  if (st == ORACLE_OK) {
    REAL(out)[0] = mpfr_get_d(v, MPFR_RNDN);
    double e = ulps(r, v);
    REAL(out)[1] = e;
    REAL(out)[2] = (double) mpfr_get_prec(v);
    REAL(out)[3] = !ISNAN(e) && fabs(e) > mixed_from && mask ? mixed(r, v, f, A, mask, hint) : fabs(e);
  }
  UNPROTECT(1);
  return out;
}

SEXP oracle_mp_special(SEXP fn, SEXP x, SEXP y, SEXP r, SEXP mixed_from) {
  mp_setup();
  args_t A = {0};
  A.fn = lookup(CHAR(STRING_ELT(fn, 0)), special_names, 7);
  A.x = asReal(x);
  A.par[0] = asReal(y);
  mpfr_t v;
  mpfr_init2(v, START_PREC);
  int st = ziv(v, eval_special, &A, 0);
  int mask = A.fn == SF_BETA || A.fn == SF_LBETA ? 3 : 1;
  SEXP out = result(st, v, asReal(r), eval_special, &A, mask, 0, asReal(mixed_from));
  mpfr_clear(v);
  return out;
}

SEXP oracle_mp_bessel(SEXP kind, SEXP x, SEXP nu, SEXP scaled, SEXP r, SEXP mixed_from) {
  mp_setup();
  args_t A = {0};
  A.fn = lookup(CHAR(STRING_ELT(kind, 0)), bessel_names, 4);
  A.x = asReal(x);
  A.par[0] = asReal(nu);
  A.scaled = asLogical(scaled);
  mpfr_t v;
  mpfr_init2(v, START_PREC);
  int st = ziv(v, eval_bessel, &A, bessel_hint(&A));
  SEXP out = result(st, v, asReal(r), eval_bessel, &A, 3, bessel_hint(&A), asReal(mixed_from));
  mpfr_clear(v);
  return out;
}

static void dist_args(args_t *A, SEXP dist, SEXP pars, SEXP lower, SEXP logp) {
  A->dist = lookup(CHAR(STRING_ELT(dist, 0)), dist_names, D_NDIST);
  for (int i = 0; i < 3; i++) A->par[i] = i < LENGTH(pars) ? REAL(pars)[i] : 0;
  A->lower = asLogical(lower);
  A->logp = asLogical(logp);
}

SEXP oracle_mp_dist(SEXP dist, SEXP what, SEXP x, SEXP pars, SEXP lower, SEXP logp, SEXP r,
                    SEXP mixed_from, SEXP perturb) {
  mp_setup();
  args_t A = {0};
  dist_args(&A, dist, pars, lower, logp);
  A.fn = !strcmp(CHAR(STRING_ELT(what, 0)), "d") ? W_D : W_P;
  A.x = asReal(x);
  mpfr_t v;
  mpfr_init2(v, START_PREC);
  int st = ziv(v, eval_dist, &A, 0);
  SEXP out = result(st, v, asReal(r), eval_dist, &A, asInteger(perturb), 0, asReal(mixed_from));
  mpfr_clear(v);
  return out;
}

/* A continuous quantile's backward error: with F the requested tail and
 * scale, x- and x+ the doubles next to R's x,
 *   0                                      if p is within [F(x-), F(x+)]
 *   |F(x) - p| / (ulp(p) + |F(x+) - F(x-)| / 2)   otherwise,
 * so a correctly rounded quantile scores 0, and one k ulps of x off
 * about k. Returns c(measure, the best of x-, x, x+ or NA, unused). */
SEXP oracle_mp_qcheck(SEXP dist, SEXP pars, SEXP lower, SEXP logp, SEXP p, SEXP xr, SEXP lo, SEXP hi,
                      SEXP perturb) {
  int mask = asInteger(perturb);
  mp_setup();
  args_t A = {0};
  dist_args(&A, dist, pars, lower, logp);
  A.fn = W_P;
  double pd = asReal(p), x = asReal(xr), slo = asReal(lo), shi = asReal(hi);
  double xs[3] = {nextafter(x, R_NegInf), x, nextafter(x, R_PosInf)};
  if (isinf(x) && x > 0) xs[0] = DBL_MAX, xs[2] = x;
  if (isinf(x) && x < 0) xs[0] = x, xs[2] = -DBL_MAX;
  mpfr_t F[3], d, num, den;
  int st = ORACLE_OK;
  for (int i = 0; i < 3; i++) {
    mpfr_init2(F[i], START_PREC);
    double xi = xs[i];
    /* outside the support the tails are 0 and 1 */
    if (xi <= slo || xi >= shi || isinf(xi)) {
      int below = xi <= slo;
      int lowerval = below ? 0 : 1; /* lower tail there */
      double v = A.lower ? lowerval : 1 - lowerval;
      mpfr_set_d(F[i], A.logp ? log(v) : v, MPFR_RNDN);
      continue;
    }
    A.x = xi;
    if (st == ORACLE_OK) st = ziv(F[i], eval_dist, &A, 0);
  }
  SEXP out = PROTECT(allocVector(REALSXP, 3));
  REAL(out)[0] = REAL(out)[1] = REAL(out)[2] = NA_REAL;
  if (st == ORACLE_OK && !ISNAN(x) && !ISNAN(pd)) {
    mpfr_prec_t pp = mpfr_get_prec(F[0]);
    for (int i = 1; i < 3; i++) if (mpfr_get_prec(F[i]) > pp) pp = mpfr_get_prec(F[i]);
    mpfr_inits2(pp + 64, d, num, den, (mpfr_ptr) 0);
    /* the tail's direction: increasing in x for the lower tail */
    int lo_i = A.lower ? 0 : 2, hi_i = A.lower ? 2 : 0;
    int inside = mpfr_cmp_d(F[lo_i], pd) <= 0 && mpfr_cmp_d(F[hi_i], pd) >= 0;
    if (inside) {
      REAL(out)[0] = 0;
    } else {
      mpfr_sub_d(num, F[1], pd, MPFR_RNDN);
      mpfr_abs(num, num, MPFR_RNDN);
      mpfr_sub(den, F[2], F[0], MPFR_RNDN);
      mpfr_abs(den, den, MPFR_RNDN);
      mpfr_div_2ui(den, den, 1, MPFR_RNDN);
      mpfr_set_ui(d, 1, MPFR_RNDN);
      {
        mpfr_t pv;
        mpfr_init2(pv, 64);
        mpfr_set_d(pv, pd, MPFR_RNDN);
        /* p's own ulp; on the log scale near 0, the ulp of p itself
         * (DBL_EPSILON on log p), as for d and p */
        mpfr_exp_t ue = ulp_exp(pv);
        if (A.logp && ue < -52) ue = -52;
        mpfr_mul_2si(d, d, ue, MPFR_RNDN);
        mpfr_clear(pv);
      }
      mpfr_add(den, den, d, MPFR_RNDN);
      /* the parameters' share of the mixed error: half the move of F
       * at R's x when each parameter moves by an ulp either way */
      if (R_FINITE(x) && x > slo && x < shi) {
        for (int i = 1; i < 4; i++) {
          if (!(mask & (1 << i))) continue;
          for (int side = -1; side <= 1; side += 2) {
            args_t B = A;
            B.x = x;
            double nv = nextafter(B.par[i - 1], side < 0 ? R_NegInf : R_PosInf);
            if (!R_FINITE(nv) || !R_FINITE(B.par[i - 1])) continue;
            B.par[i - 1] = nv;
            mpfr_t w;
            mpfr_init2(w, START_PREC);
            if (ziv(w, eval_dist, &B, 0) == ORACLE_OK && mpfr_number_p(w) && mpfr_number_p(F[1])) {
              mpfr_sub(w, w, F[1], MPFR_RNDN);
              mpfr_abs(w, w, MPFR_RNDN);
              mpfr_div_2ui(w, w, 1, MPFR_RNDN);
              mpfr_add(den, den, w, MPFR_RNDN);
            }
            mpfr_clear(w);
          }
        }
      }
      mpfr_div(num, num, den, MPFR_RNDN);
      REAL(out)[0] = mpfr_get_d(num, MPFR_RNDN);
    }
    /* the best of the three: the one whose F is nearest p */
    double best = NA_REAL;
    if (inside) {
      int bi = 1;
      mpfr_t e1;
      mpfr_init2(e1, pp + 64);
      mpfr_sub_d(e1, F[1], pd, MPFR_RNDN);
      mpfr_abs(e1, e1, MPFR_RNDN);
      for (int i = 0; i < 3; i += 2) {
        if (isinf(xs[i]) || isinf(x)) continue;
        mpfr_sub_d(d, F[i], pd, MPFR_RNDN);
        mpfr_abs(d, d, MPFR_RNDN);
        if (mpfr_cmp(d, e1) < 0) {
          mpfr_set(e1, d, MPFR_RNDN);
          bi = i;
        }
      }
      mpfr_clear(e1);
      best = xs[bi];
    }
    REAL(out)[1] = best;
    mpfr_clears(d, num, den, (mpfr_ptr) 0);
  }
  for (int i = 0; i < 3; i++) mpfr_clear(F[i]);
  UNPROTECT(1);
  return out;
}

/* A discrete quantile k: the requested tail and scale F at k - 1 and k,
 * each as (F - p) / |p| (or F - p on the log scale), rounded to double:
 * R's answer is right when F(k-1) < p <= F(k) for the lower tail. */
SEXP oracle_mp_qdiscrete(SEXP dist, SEXP pars, SEXP lower, SEXP logp, SEXP p, SEXP k) {
  mp_setup();
  args_t A = {0};
  dist_args(&A, dist, pars, lower, logp);
  A.fn = W_P;
  double pd = asReal(p), kd = asReal(k);
  SEXP out = PROTECT(allocVector(REALSXP, 2));
  for (int i = 0; i < 2; i++) {
    double xi = kd - 1 + i;
    mpfr_t F, d;
    mpfr_init2(F, START_PREC);
    int st = ORACLE_OK;
    if (xi < 0) {
      double v = A.lower ? 0 : 1;
      mpfr_set_d(F, A.logp ? log(v) : v, MPFR_RNDN);
    } else {
      A.x = xi;
      st = ziv(F, eval_dist, &A, 0);
    }
    if (st != ORACLE_OK || ISNAN(kd)) {
      REAL(out)[i] = NA_REAL;
    } else {
      mpfr_init2(d, mpfr_get_prec(F) + 64);
      mpfr_sub_d(d, F, pd, MPFR_RNDN);
      if (!A.logp && pd != 0) mpfr_div_d(d, d, fabs(pd), MPFR_RNDN);
      REAL(out)[i] = mpfr_get_d(d, MPFR_RNDN);
      mpfr_clear(d);
    }
    mpfr_clear(F);
  }
  UNPROTECT(1);
  return out;
}

/* MPFR's version, for the summaries. */
SEXP oracle_mpfr_version(void) {
  return mkString(mpfr_get_version());
}

/* For the oracle's self-test: Q(a, y) by MPFR's own gamma_inc, to check
 * the series and continued fraction above. */
SEXP oracle_mp_gamma_inc(SEXP a, SEXP y) {
  mp_setup();
  mpfr_t A, Y, G, Q;
  mpfr_inits2(200, A, Y, G, Q, (mpfr_ptr) 0);
  mpfr_set_d(A, asReal(a), MPFR_RNDN);
  mpfr_set_d(Y, asReal(y), MPFR_RNDN);
  mpfr_gamma_inc(Q, A, Y, MPFR_RNDN);
  mpfr_gamma(G, A, MPFR_RNDN);
  mpfr_div(Q, Q, G, MPFR_RNDN);
  double q = mpfr_get_d(Q, MPFR_RNDN);
  mpfr_clears(A, Y, G, Q, (mpfr_ptr) 0);
  return ScalarReal(q);
}
