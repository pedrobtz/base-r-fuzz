# rbugs-59: Intermediate overflow or underflow in Weibull, Cauchy, lognormal and F densities and tails

| | |
| --- | --- |
| r-findings draft | [pedrobtz/r-findings#59](https://github.com/pedrobtz/r-findings/issues/59) |
| stage | 11 |
| harness | distributions |
| platforms | all |
| R versions | 4.6.2, R-devel r91153 to r91163 |
| Bugzilla | duplicate in part: the `dweibull()` cases are [PR#19264](https://bugs.r-project.org/show_bug.cgi?id=19264) (UNCONFIRMED, open); related to [PR#9080](https://bugs.r-project.org/show_bug.cgi?id=9080) and [PR#15162](https://bugs.r-project.org/show_bug.cgi?id=15162) (CLOSED FIXED); checked 2026-12-27 |

## Reproduction

```r
pweibull(1e-200, 2, log.p = TRUE)   # -Inf; MPFR -921.03403719761832
dweibull(1e-200, 3, log = TRUE)     # -Inf; MPFR -919.93542490895015
dweibull(1.3494840856874362, 918.84048795700073, 0.5)  # NaN; MPFR 0
dcauchy(1e160, log = TRUE)          # -Inf; MPFR -737.97195964394405
dlnorm(4.6663180925160944e-302, 0, 17)  # 0; MPFR 9.5271938344541448e-63
df(1e-310, 0.5, 10)                 # Inf; MPFR 6.0511245236186004e+231
df(1e-318, 1e-5, 27)                # NaN, "NaNs produced"; MPFR Inf
pf(1e-318, 1e-5, 27)                # 0;   MPFR 0.99628746647791644
```

The references are MPFR's (`oracle::mp_special()`, `mp_bessel()`,
`mp_dist()`), correctly rounded at 53 bits; see
`harnesses/lib/maths.R` for how the error is measured.

## Cause

Each formula forms a power or a square that leaves the double range
before the result does:

- `pweibull()` (`src/nmath/pweibull.c`, line 38) computes `-pow(x /
  scale, shape)`, which underflows to 0, so the log lower tail is
  log(0); `dweibull()` (`dweibull.c`, line 41) computes `pow(x /
  scale, shape - 1)`, which overflows or underflows, giving -Inf, Inf
  or Inf·0 = NaN.
- `dcauchy()` (`dcauchy.c`, lines 40 and 41) computes `1. + y * y`,
  which overflows for |y| above 1e154.
- `dlnorm()` (`dlnorm.c`, line 45) computes `exp(-0.5 * y * y)`
  before dividing by x, so it underflows though the quotient does
  not.
- `df()` (`df.c`, line 68) computes `f = m*m*q / (2*p*(m+n))` with p =
  x·m/(n + x·m), which underflows to 0: f is Inf, and when
  `dbinom_raw()` then returns 0 for p = 0 the product is NaN.
- `pf()` (`pf.c`, line 58) computes `df1 * x / (df2 + df1 * x)`, which
  underflows to 0, so `pbeta()` gets x = 0.

All of them have a log-scale or rescaled form that stays in range.

Lines are those of trunk r91162.

## Bugzilla and R-devel

[PR#19264](https://bugs.r-project.org/show_bug.cgi?id=19264) (2026-10-29, "dweibull() returns NaN or a wrong infinite
value when intermediate values overflow", UNCONFIRMED, open) is the
`dweibull()` part. [PR#9080](https://bugs.r-project.org/show_bug.cgi?id=9080) (2006) fixed another `dweibull()` NaN,
and [PR#15162](https://bugs.r-project.org/show_bug.cgi?id=15162) (2013) an underflow in `pt()` and `pf()`. Nothing
covers the others. R-devel's NEWS has no entry for it.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-findings#59`, 20 rows, platform `*`:

- `distributions: dcauchy: infinite: far tail`
- `distributions: dcauchy: infinite: parameter above 1e5`
- `distributions: dcauchy: infinite: parameter below 1e-3`
- `distributions: df: NaN: parameter below 1e-3`
- `distributions: df: infinite: ordinary`
- `distributions: df: infinite: parameter below 1e-3`
- `distributions: dlnorm: zero: tail`
- `distributions: dweibull: NaN: far tail`
- `distributions: dweibull: NaN: ordinary`
- `distributions: dweibull: NaN: parameter above 1e5`
- `distributions: dweibull: NaN: parameter below 1e-3` (from base-r-fuzz#34's fuzz run 52064110311: `dweibull(4.2439915819305446e-314, 4.3884837452878855e-05, 1)` is NaN; `pow(x, shape - 1)` overflows and the density is Inf)
- `distributions: dweibull: infinite: far tail`
- `distributions: dweibull: infinite: parameter above 1e5`
- `distributions: dweibull: infinite: parameter below 1e-3`
- `distributions: pf: infinite: parameter below 1e-3`
- `distributions: pf: more than the tolerance: parameter below 1e-3`
- `distributions: pf: zero: parameter below 1e-3`
- `distributions: pweibull: infinite: far tail`
- `distributions: pweibull: infinite: parameter above 1e5`
- `distributions: pweibull: infinite: parameter below 1e-3`

Corpus seeds: `corpus/distributions/r-findings-59-*` (16 files).

## Evidence

- [CI run 52026719172](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52026719172) and [run 52034606631](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52034606631) (fuzz.yml, budget 120 s, all eight jobs)
- [CI run 52026721953](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52026721953) (sanitised.yml): the same fingerprints on R-devel r91163 with ASan and UBSan, and no sanitizer report
- Arb, independently of MPFR, gives the same reference for every value quoted
  above (2026-12-31, `scripts/audit/`)
