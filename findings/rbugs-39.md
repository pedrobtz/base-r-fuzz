# rbugs-39: `seq.int()` with `length.out` gives NA where a sequence reaches -2^31

| | |
| --- | --- |
| r-findings draft | [pedrobtz/r-findings#39](https://github.com/pedrobtz/r-findings/issues/39) |
| stage | 8 |
| harness | altrep_compare |
| platforms | all |
| R versions | 4.6.2 only |
| Bugzilla | fixed in R-devel [r90933](https://github.com/r-devel/r-svn/commit/1670ac67470218ed78ded17547c839bd5ac6b2c5); checked 2026-12-26 |

## Reproduction

```r
M <- .Machine$integer.max
seq.int(-M, by = -1, length.out = 2)        # -2147483647 NA
seq.int(to = -M, by = 1, length.out = 2)    # NA -2147483647
seq.int(-M - 1, length.out = 2)             # NA -2147483647
```

The sequences are -2147483647, -2147483648 and so on, which are
doubles.

## Cause

`do_seq()` in `src/main/seq.c` takes the integer branch when `from` and
`to` are `>= INT_MIN`, and `INT_MIN` is `NA_integer_`.

## Bugzilla and R-devel

Fixed in trunk r90933 ("fix seq.int(..., length.out = n) edge case
behaviour"): the bounds are now `> INT_MIN`, with a NEWS item and
regression tests in `tests/reg-tests-1e.R`. No Bugzilla report.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-findings#39` (`*`), 6 rows: the
`altrep_compare` fingerprints `construct seq.int by|to by|length.out:
NA: integer min|past integer min`.
The R-devel jobs do not see them. The rows are `*` because
`scripts/run.R` matches rows by platform, not by R version; an R-devel
job lists them as unseen, which does not fail it.

## Evidence

- Local runs on macOS arm64, R 4.6.2 (Stage 8, PR #21)
- [CI run 51937244321](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51937244321) (PR #21): the four R 4.6.2 jobs and none of the R-devel jobs
