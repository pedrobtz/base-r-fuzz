# rbugs-69: `qwilcox()` and `qsignrank()` are wrong for p below about 1e-15

| | |
| --- | --- |
| r-findings draft | [pedrobtz/r-findings#69](https://github.com/pedrobtz/r-findings/issues/69) |
| stage | after 12 |
| harness | exact_tests |
| platforms | found on macOS x86_64; expected on all |
| R versions | 4.6.2; same code in R-devel |
| Bugzilla | no report of this found; [PR#19375](https://bugs.r-project.org/show_bug.cgi?id=19375) (CLOSED) is about vectors of sizes; checked 2026-12-31 |

## Reproduction

```r
p <- 1.5688959883940068e-15                 # P(W <= 4) for m = n = 28
qwilcox(p, 28, 28)                          # 0; should be 4
qwilcox(p, 28, 28, lower.tail = FALSE)      # 778; should be 779
p <- 2.6645352591003757e-15                 # P(V <= 2) for n = 50
qsignrank(p, 50)                            # 0; should be 2
qsignrank(p, 50, lower.tail = FALSE)        # 1271; should be 1272
```

## Cause

From reading the source. Both take p to a lower, non-log probability
(`R_DT_qIv()`, as in rbugs-58), which loses small upper tails, then
subtract an absolute fuzz of `10 * DBL_EPSILON`, about 2.2e-15
(`src/nmath/wilcox.c`, lines 274, 285 and 294; `signrank.c`, lines 199,
207 and 216). A p below the fuzz always gives the end of the support.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-findings#69`, 4 rows, platform `*`:

- `exact_tests: qwilcox lower: below the quantile: p below 1e-10`
- `exact_tests: qwilcox upper: below the quantile: p below 1e-10`
- `exact_tests: qsignrank lower: below the quantile: p below 1e-10`
- `exact_tests: qsignrank upper: below the quantile: p below 1e-10`

Corpus seeds: `corpus/exact_tests/qwilcox-*` and `qsignrank-*` (4 files).
