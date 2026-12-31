# rbugs-68: `ansari.test()`'s exact upper tail cancels: small p-values come out as 0 or wrong

| | |
| --- | --- |
| r-findings draft | [pedrobtz/r-findings#68](https://github.com/pedrobtz/r-findings/issues/68) |
| stage | after 12 |
| harness | exact_tests |
| platforms | found on macOS x86_64; expected on all |
| R versions | 4.6.2; same code in R-devel |
| Bugzilla | no matching title; checked 2026-12-31 |

## Reproduction

```r
x <- 15:42; y <- c(1:14, 43:56)
ansari.test(x, y, alternative = "less", exact = TRUE)$p.value     # 0
ansari.test(x, y, exact = TRUE)$p.value                           # 0
ansari.test(y, x, alternative = "greater", exact = TRUE)$p.value  # 1.3074133236616724e-16
```

The first and third are the same p-value, the samples being swapped; counting the subsets gives 1.3074133236616722e-16. With `x <- 21:60; y <- c(1:20, 61:80)` they are 1.7e-15 and 9.3e-24.

## Cause

`ansari.test()` computes the upper tail as
`1 - pansari(STATISTIC - 1, m, n)`
(`src/library/stats/R/ansari.test.R`, lines 59 and 64).
[PR#19319](https://bugs.r-project.org/show_bug.cgi?id=19319) was the
same defect in `cor.test(method = "kendall")`, fixed in r90891. The
harness finds that one too on R 4.6.2; its rows name the PR.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-findings#68`, 6 rows, platform `*`:

- `exact_tests: ansari less: more than the tolerance: ordinary`
- `exact_tests: ansari less: more than the tolerance: p below 1e-10`
- `exact_tests: ansari less: zero: p below 1e-10`
- `exact_tests: ansari two.sided: more than the tolerance: ordinary`
- `exact_tests: ansari two.sided: more than the tolerance: p below 1e-10`
- `exact_tests: ansari two.sided: zero: p below 1e-10`

Corpus seeds: `corpus/exact_tests/ansari-*` (2 files).
