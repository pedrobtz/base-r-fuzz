# rbugs-60: `df()` loses the smaller degrees of freedom, and `qf()` cancels

| | |
| --- | --- |
| r-findings draft | [pedrobtz/r-findings#60](https://github.com/pedrobtz/r-findings/issues/60) |
| stage | 11 |
| harness | distributions |
| platforms | all |
| R versions | 4.6.2, R-devel r91153 to r91163 |
| Bugzilla | no prior report; checked 2026-12-27 |

## Reproduction

```r
df(0.0044863965076729073, 2027517145.5, 2.7729411926635805e-06)
  # 0.00030547505074345017; MPFR 0.00030894009589784696 (1% off)
qf(1e-20, 1, 28)   # 0, and pf(0, 1, 28) is 0, not 1e-20
```

The references are MPFR's (`oracle::mp_special()`, `mp_bessel()`,
`mp_dist()`), correctly rounded at 53 bits; see
`harnesses/lib/maths.R` for how the error is measured.

## Cause

`df()` (`src/nmath/df.c`, line 65) calls `dbinom_raw((m-2)/2,
(m+n-2)/2, p, q)`; when n is much smaller than m, (m+n-2)/2 rounds n
away, and the density is off by up to a percent. `qf()`
(`src/nmath/qf.c`, line 53) returns `(1/qbeta(...) - 1) * (df2 /
df1)`, and its own FIXME says the subtraction cancels when the
`qbeta()` value is near 1, which it is for small p: `qf(1e-20, 1,
28)` is 0. Lines 43 and 49 replace the distribution by its df = Inf
limit past 4e5, which probably adds to the misses with large degrees
of freedom (`qf: more than the tolerance from the quantile: parameter
above 1e5`); `qbeta()`'s own accuracy (rbugs-62) may too.

Lines are those of trunk r91162.

## Bugzilla and R-devel

No report on Bugzilla covers `df()` with n much smaller than m or the cancellation in `qf()`. R-devel's NEWS has no entry for it.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-findings#60`, 8 rows, platform `*`:

- `distributions: df: more than the tolerance: ordinary`
- `distributions: df: more than the tolerance: parameter above 1e5`
- `distributions: df: more than the tolerance: parameter below 1e-3`
- `distributions: qf: more than the tolerance from the quantile: far tail`
- `distributions: qf: more than the tolerance from the quantile: ordinary`
- `distributions: qf: more than the tolerance from the quantile: parameter above 1e5`
- `distributions: qf: more than the tolerance from the quantile: parameter below 1e-3`
- `distributions: qf: more than the tolerance from the quantile: tail`

Corpus seeds: `corpus/distributions/r-findings-60-*` (8 files).

## Evidence

- [CI run 52026719172](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52026719172) and [run 52034606631](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52034606631) (fuzz.yml, budget 120 s, all eight jobs)
- [CI run 52026721953](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52026721953) (sanitised.yml): the same fingerprints on R-devel r91163 with ASan and UBSan, and no sanitizer report
- Arb gives the same `df()` reference, and puts `qf(1e-20, 1, 28)` near
  1.599e-40, not 0 (2026-12-31, `scripts/audit/`)
