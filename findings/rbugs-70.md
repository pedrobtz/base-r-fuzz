# rbugs-70: `ks.test()`'s exact p-value is 0 on arm64 when the samples do not overlap

| | |
| --- | --- |
| r-findings draft | [pedrobtz/r-findings#70](https://github.com/pedrobtz/r-findings/issues/70) |
| stage | after 12 |
| harness | exact_tests |
| platforms | macOS arm64, Windows arm64 |
| R versions | 4.6.2, R-devel |
| Bugzilla | no matching title; checked 2026-12-31 |

## Reproduction

```r
ks.test(1:9, 10:21)$p.value   # 0 on arm64; should be 2 / choose(21, 9) = 6.804341e-06
psmirnov(1 + 2^-52, c(9, 12), lower.tail = FALSE)   # 0 on every platform
```

## Cause

`ks.test.default()` takes the statistic from the cumulative sum of steps
of 1 / m and -1 / n (`src/library/stats/R/ks.test.R`, line 54). For
samples that do not overlap D is 1, but where `long double` is `double`
the sum can be 1 + 2^-52, and `psmirnov()` gives 0 for the upper tail of
any q above 1 (line 308). On x86_64 the 80-bit accumulator of `cumsum()`
hides it. With the lower sample first it happens for m = 9, 11, 18, 20,
21, 25 and more, with and without ties.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-findings#70`, 24 rows, platforms
`macos-aarch64` and `windows-aarch64`:

- `exact_tests: ks <alternative>: zero: <class>`, for the three
  alternatives, with and without ties, `ordinary` and `p below 1e-10`

Corpus seeds: `corpus/exact_tests/r-findings-70-*` (2 files).

## Evidence

- [run 53019187714](https://github.com/pedrobtz/base-r-fuzz/actions/runs/53019187714)
  (PR #48): all four arm64 jobs, and none of the x86_64 ones
