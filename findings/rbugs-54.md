# rbugs-54: `beta()` is up to about 1600 ulps off for a + b below 171.6

| | |
| --- | --- |
| r-findings draft | [pedrobtz/r-findings#54](https://github.com/pedrobtz/r-findings/issues/54) |
| stage | 11 |
| harness | special_functions |
| platforms | all |
| R versions | 4.6.2, R-devel r91153 to r91163 |
| Bugzilla | no prior report; checked 2026-12-27 |

## Reproduction

```r
beta(148.0000268, 6.08e-13)    # 1644736842099.6372; MPFR 1644736842099.6921 (225 ulps)
beta(0.99999862449855215, 28.068491237936541)  # 0.035627330185646025; MPFR 0.035627330185646268 (35 ulps)
lbeta(148.0000268, 6.08e-13)   # within 0.03 ulps of MPFR
```

The references are MPFR's (`oracle::mp_special()`, `mp_bessel()`,
`mp_dist()`), correctly rounded at 53 bits; see
`harnesses/lib/maths.R` for how the error is measured.

## Cause

`beta()` (`src/nmath/beta.c`, line 80) multiplies `1/gammafn(a+b)`,
`gammafn(a)` and `gammafn(b)`. Past |x| = 10 `gammafn()` computes
exp(lgamma) through Stirling's series, so each factor carries a
relative error of about |log Γ(x)|·ε; near a + b = 171 that is up to
about 700 ulps a factor, and the errors of Γ(a + b) and Γ(a) do not
cancel. `lbeta()` on the same inputs is within an ulp, so
`exp(lbeta(a, b))`, or the `lbeta()` branch that `beta()` already
uses above `xmax`, would be accurate. The harness allows 8 ulps plus
4·|log value| for `gamma()` past |x| = 10, and 8 ulps for `beta()`
below `xmax`, where nothing in R's documentation promises less.

Lines are those of trunk r91162.

## Bugzilla and R-devel

No report on Bugzilla is about `beta()`'s accuracy below `xmax`. R-devel's NEWS has no entry for it.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-findings#54`, 1 rows, platform `*`:

- `special_functions: beta: more than the tolerance: a + b below 171.6`

Corpus seeds: `corpus/special_functions/r-findings-54-beta-tol-a-b-below-171.6`.

## Evidence

- [CI run 52026719172](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52026719172) and [run 52034606631](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52034606631) (fuzz.yml, budget 120 s, all eight jobs)
- [CI run 52026721953](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52026721953) (sanitised.yml): the same fingerprints on R-devel r91163 with ASan and UBSan, and no sanitizer report
- Arb, independently of MPFR, gives the same reference for every value quoted
  above (2026-12-31, `scripts/audit/`)
