# rbugs-67: `qgamma()` and `qchisq()` return `-Inf`, `NaN` or `Inf` in upper log tails below about -1e206

| | |
| --- | --- |
| r-findings draft | [pedrobtz/r-findings#67](https://github.com/pedrobtz/r-findings/issues/67) |
| stage | after 12 |
| harness | distributions |
| platforms | found on macOS x86_64; expected on all |
| R versions | 4.6.2; same code in R-devel |
| Bugzilla | no matching title among the reports on `qgamma()`; checked 2026-12-31 |

## Reproduction

```r
qgamma(-1e205, 0.25, lower.tail = FALSE, log.p = TRUE)  # 1e+205, right
qgamma(-1e207, 0.25, lower.tail = FALSE, log.p = TRUE)  # -Inf; should be 1e+207
qgamma(-1e207, 1, lower.tail = FALSE, log.p = TRUE)     # NaN, with a warning
qgamma(-1e207, 3.7, lower.tail = FALSE, log.p = TRUE)   # Inf
```

## Cause

From reading the source, not from a patched build. `qchisq_appr()`
(`src/nmath/qgamma.c`, line 88) cubes `qnorm(p)`, about
sqrt(2 |log p|), which overflows once log p is below about -1e206.
Line 95 then gives -Inf, NaN or Inf as shape - 1 is negative, zero or
positive, and `qgamma()` skips its Newton steps because the start is
not finite.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-findings#67`, 2 rows, platform `*`:

- `distributions: qgamma: more than the tolerance from the quantile: far tail`
- `distributions: qchisq: more than the tolerance from the quantile: far tail`

Corpus seeds: `corpus/distributions/r-findings-67-*` (2 files).

## Evidence

- [PR #47](https://github.com/pedrobtz/base-r-fuzz/pull/47), found by
  trying the ranges r-devel/r-oss-fuzz covers
