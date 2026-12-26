# rbugs-38b: From 2^52 the `sum()` of a `compact_realseq` is not its correctly rounded sum

| | |
| --- | --- |
| r-findings draft | [pedrobtz/r-findings#38](https://github.com/pedrobtz/r-findings/issues/38) |
| stage | 8 |
| harness | altrep_compare |
| platforms | all |
| R versions | 4.6.2, R-devel |
| Bugzilla | no prior report; checked 2026-12-26 |

## Reproduction

```r
y <- 2^52:(2^52 + 99)               # every element is a double
sprintf("%.0f", sum(y))             # 450359962737054592
sprintf("%.0f", 100 * 2^52 + 4950)  # 450359962737054528, the exact sum
```

`?sum` lets the result depend on the platform's accumulator, so the
harness accepts the sum of an ordinary copy or the correctly rounded
exact sum of the elements. The closed form is neither: on macOS arm64,
where long double is double, `sum(y + 0)` is 450359962737054080, and
with an 80-bit accumulator it is the exact sum.

## Cause

`compact_realseq_Sum()` in `src/main/altclasses.c` returns
`(size / 2.0) * (n1 + n1 + inc * (size - 1))`. The bracket is rounded
when `2 * n1` passes 2^53, so from 2^52 on the sum is not correctly
rounded, and past 2^53 it is the sum of the unrounded sequence, not of
the elements.

## Bugzilla and R-devel

No report (searched for compact, ALTREP sum, 2^53). The method is the
same in trunk r91162. Its sibling in the same issue is
[rbugs-38a](rbugs-38a.md).

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-findings#38` (`*`), 3 rows whose
note starts "compact_realseq_Sum": the `altrep_compare` fingerprints
`sum: value: value` of a `compact_realseq`, with no edge, integer limits
or past 2^53.

## Evidence

- Local runs on macOS arm64, R 4.6.2 (Stage 8, PR #21)
- [CI run 51937244321](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51937244321) (PR #21): all eight jobs, R 4.6.2 and R-devel
