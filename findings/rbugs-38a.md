# rbugs-38a: Past 2^53 a `compact_realseq` gives other elements by region than one at a time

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
x <- 2^53:(2^53 + 8)                # a compact_realseq
vapply(1:9, function(i) x[[i]], 0) - 2^53   # 0 0 2 4 4 4 6 8 8
unique(x) - 2^53                    # 0 4 8
unique(x + 0) - 2^53                # 0 2 4 6 8
```

Past 2^53 consecutive integers are not all doubles, but the vector
still has definite elements, and every way of reading it must give the
same ones.

## Cause

In `src/main/altclasses.c`, `compact_realseq_Elt()` and the expansion
in `compact_realseq_Dataptr()` compute `n1 + inc * i`, one rounding,
but `compact_realseq_Get_region()` computes `n1 + k + i` (or
`n1 - k - i`), two roundings, so a region that does not start at 0
holds other values. `unique()` and `duplicated()` read a sorted vector
by region from element 2 (`sorted_Duplicated()` in `unique.c`).

## Bugzilla and R-devel

No report (searched for compact, Get_region, 2^53). The method is the
same in trunk r91162. Its sibling in the same issue is
[rbugs-38b](rbugs-38b.md).

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-findings#38` (`*`), 12 rows whose
note starts "compact_realseq_Get_region": the `altrep_compare`
fingerprints `unique` and `duplicated` (`value: length` or `value:
value`) of a `compact_realseq`, or a wrapper of one, `past 2^53`.

## Evidence

- Local runs on macOS arm64, R 4.6.2 (Stage 8, PR #21)
- [CI run 51937244321](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51937244321) (PR #21): all eight jobs, R 4.6.2 and R-devel
