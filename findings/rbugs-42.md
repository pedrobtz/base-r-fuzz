# rbugs-42: `signif(x, digits)` for digits 17 to 22 changes x

| | |
| --- | --- |
| r-findings draft | [pedrobtz/r-findings#42](https://github.com/pedrobtz/r-findings/issues/42) |
| stage | 9 |
| harness | round_signif |
| platforms | all |
| R versions | 4.6.2, R-devel |
| Bugzilla | no prior report; related to [PR#18889](https://bugs.r-project.org/show_bug.cgi?id=18889) (CLOSED FIXED); checked 2026-12-26 |

## Reproduction

```r
x <- 0x1.fb587ffffffffp+16
sprintf("%a", signif(x, 19))   # "0x1.fb587fffffffep+16", not x
signif(x, 22) == x             # FALSE: 129880.5
signif(x, 23) == x             # TRUE
```

17 significant digits name every double, so rounding to 17 or more
digits must give x back. About 10% of the harness's doubles change
under some digits from 17 to 22, in every magnitude class: ordinary,
above 1e300, below 1e-300 and subnormal.

## Cause

`fprec()` in `src/nmath/fprec.c` returns x unchanged only when
`dig > MAX_DIGITS` (22). Below that it computes
`nearbyint(x * pow10) / pow10` (or the `/ pow10 * pow10` and
`p10` variants), and the product `x * 10^e` is rounded before
`nearbyint()`, so the result is a neighbour of x. Its "LARGE or small"
branch, for `|log10(x)| >= 306`, adds 0.5 and takes `floor()`, with
the same effect. `fround()` has the guard this lacks: `if (l10x + dig >
DBL_DIG) return sgn * x;`.

## Bugzilla and R-devel

PR#18889 ("`signif(<very large>, dig)` truncates wrongly", fixed in
r88193) changed the large branch for `signif(1.0055e308, 3)`; it does
not cover digits past 16. No other report. Trunk r91162 has the same
code, and R-devel's NEWS has no entry.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-findings#42` (`*`), 4 rows:
`round_signif: signif: digits 17..22: not x: ordinary|above
1e300|below 1e-300|subnormal`. Corpus seeds:
`corpus/round_signif/seed-signif-19` and `seed-signif-22`.

## Evidence

- Local runs on macOS arm64, R 4.6.2 (Stage 9, PR #24)
- [CI run 51976343958](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51976343958) (PR #24): all eight jobs
