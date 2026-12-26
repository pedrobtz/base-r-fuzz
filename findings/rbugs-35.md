# rbugs-35: `sort()`, `order()` and `sort.list()` with `na.last = NA` keep the NAs of a vector known to be sorted

| | |
| --- | --- |
| r-findings draft | [pedrobtz/r-findings#35](https://github.com/pedrobtz/r-findings/issues/35) |
| stage | 8 |
| harness | altrep_compare |
| platforms | all |
| R versions | 4.6.2, R-devel |
| Bugzilla | no prior report; checked 2026-12-26 |

## Reproduction

```r
x <- sort(c(3, NA, 1), na.last = TRUE)   # a wrapper: sorted, NA last
order(x, na.last = NA)        # 1 2 3, should be 1 2
x <- sort(c(3, NA, 1), na.last = TRUE)
sort.list(x, na.last = NA)    # 1 2 3, should be 1 2
x <- sort(c(3, NA, 1), na.last = TRUE)
sort(x, na.last = NA)         # 1 3 NA, should be 1 3
y <- sort(c(3L, NA, 1L), decreasing = TRUE, na.last = TRUE)
sort(y, decreasing = TRUE, na.last = NA)   # 3 1 NA, should be 3 1
```

`?sort` and `?order`: "If `NA`, they are removed". Each call has to
come first: anything that asks for a writable data pointer, printing
included, clears the wrapper's metadata in R 4.6.2
([PR#19356](https://bugs.r-project.org/show_bug.cgi?id=19356)) and the
ordinary path then gives the right answer.

## Cause

`sort.int()`, `order()` and `sort.list()` first call
`.Internal(sorted_fpass(x, decreasing, na.last))` and return `x` (or
`seq_along(x)`) when it is true. `makeSortEnum()` in `src/main/sort.c`
maps `na.last = NA` to "NA last" ("they were/will be removed so we say
they are 'last'"), and `fastpass_sortcheck()` accepts a vector whose
sortedness is exactly the wanted one without looking at its no-NA flag.
A vector sorted with `na.last = TRUE` that holds NA, or a compact
sequence, passes, and its NAs are not removed.

## Bugzilla and R-devel

No report (searched for na.last, sort.int, fastpass, sorted_fpass,
ALTREP). `sort.c` and `sort.R` are the same in trunk r91162.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-findings#35` (`*`), 24 rows: the
`altrep_compare` fingerprints `sort (na.last NA): value: length`,
`order (na.last NA): value: length` and `step sort (na.last NA): value:
length` of a sorted integer or double wrapper with NA (or a dim, which
comes first among the edges).
The rows list every class the bug can show under, not only those the
runs saw, so that one bug does not keep giving new fingerprints.

## Evidence

- Local runs on macOS arm64, R 4.6.2 (Stage 8, PR #21)
- [CI run 51937244321](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51937244321) (PR #21): all eight jobs, R 4.6.2 and R-devel
