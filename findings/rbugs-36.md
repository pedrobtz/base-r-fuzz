# rbugs-36: `sort()` keeps a 1-d array's `dim` and `dimnames` unless its fast path applies

| | |
| --- | --- |
| r-findings draft | [pedrobtz/r-findings#36](https://github.com/pedrobtz/r-findings/issues/36) |
| stage | 8 |
| harness | altrep_compare |
| platforms | all |
| R versions | 4.6.2, R-devel |
| Bugzilla | no prior report; checked 2026-12-26 |

## Reproduction

```r
attributes(sort(array(c(2L, 1L, 3L))))   # $dim 3
attributes(sort(array(c(1L, 2L, 3L))))   # NULL
attributes(sort(array(c(2, 1, 3))))      # $dim 3
x <- sort(c(2, 3, 1)); dim(x) <- 3L      # a sorted wrapper with a dim
attributes(sort(x))                      # NULL
```

`?sort`, Value: "All attributes are removed from the return value
(Becker et al, 1988, p. 146) except names, which are sorted." A 1-d
array keeps its `dim` (and its `dimnames`, sorted) whenever
`sort.int()` really sorts, and loses them when the vector is already
known to be sorted: an ALTREP wrapper or compact sequence marked
sorted, or an increasing ordinary integer vector.

## Cause

`sort.int()` (`src/library/base/R/sort.R`) strips the attributes other
than names only on its `sorted_fpass` branch. The radix branch returns
`x[order(x)]`, and `[` keeps the `dim` and `dimnames` of a 1-d array;
the other methods go through `.Internal(sort())`, which drops them.

## Bugzilla and R-devel

No report (searched for sort with dim, 1-d array, sort attributes).
`sort.R` is the same in trunk r91162.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-findings#36` (`*`), 64 rows: the
`altrep_compare` fingerprints `sort[ (na.last NA)]: value: attributes`
and `step sort[ (na.last NA)]: value: attributes` of an integer or
double wrapper `with dim`.
The rows list every class the bug can show under, not only those the
runs saw, so that one bug does not keep giving new fingerprints.

## Evidence

- Local runs on macOS arm64, R 4.6.2 (Stage 8, PR #21)
- [CI run 51937244321](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51937244321) (PR #21): all eight jobs, R 4.6.2 and R-devel
