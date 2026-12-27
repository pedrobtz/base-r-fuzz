# rbugs-57: `qnbinom()` runs for hours in a heavy tail

| | |
| --- | --- |
| r-findings draft | [pedrobtz/r-findings#57](https://github.com/pedrobtz/r-findings/issues/57) |
| stage | 11 |
| harness | distributions |
| platforms | all |
| R versions | 4.6.2, R-devel r91153 to r91163 |
| Bugzilla | no prior report; related to [PR#18095](https://bugs.r-project.org/show_bug.cgi?id=18095), [PR#19397](https://bugs.r-project.org/show_bug.cgi?id=19397) and [PR#19399](https://bugs.r-project.org/show_bug.cgi?id=19399) (CLOSED FIXED); checked 2026-12-27 |

## Reproduction

```r
system.time(qnbinom(0.03, size = 1, prob = 1e-8))  # 0.23 s
qnbinom(0.03, size = 1, prob = 1e-12)               # hours: the answer is about 3e10
```

The references are MPFR's (`oracle::mp_special()`, `mp_bessel()`,
`mp_dist()`), correctly rounded at 53 bits; see
`harnesses/lib/maths.R` for how the error is measured.

## Cause

`qnbinom()` and `qnbinom(mu =)` start from a Cornish-Fisher guess,
which clamps to 0 when the tail is heavy, and then search with
`DO_SEARCH_(y, 1, ...)` (`src/nmath/qDiscrete_search.h`, line 208,
`if(y < _yLarge_)`): steps of 1, so the time is linear in the
quantile. The search is interruptible, so `setTimeLimit()` stops it;
the harness gives every R call 10 seconds and reports `slow`.

Lines are those of trunk r91162.

## Bugzilla and R-devel

[PR#18095](https://bugs.r-project.org/show_bug.cgi?id=18095) (2021) fixed wrong `qnbinom()` values for large size and
small mu; [PR#19397](https://bugs.r-project.org/show_bug.cgi?id=19397) and [PR#19399](https://bugs.r-project.org/show_bug.cgi?id=19399) (December 2026) fixed hangs in
the non-central `qt()` and `qchisq()`. None covers this search. R-devel's NEWS has no entry for it.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-findings#57`, 1 rows, platform `*`:

- `distributions: qnbinom: slow: parameter below 1e-3`

Corpus seeds: `corpus/distributions/r-findings-57-qnbinom-slow-par-below-1e-3`.

## Evidence

- [CI run 52026719172](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52026719172) and [run 52034606631](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52034606631) (fuzz.yml, budget 120 s, all eight jobs)
- [CI run 52026721953](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52026721953) (sanitised.yml): the same fingerprints on R-devel r91163 with ASan and UBSan, and no sanitizer report
