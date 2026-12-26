# rbugs-22a: `formatC()` right-justifies NA unless `flag` is exactly `"-"`

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#22](https://github.com/pedrobtz/r-bugs/issues/22) |
| stage | 5 |
| harness | integer_format |
| platforms | all |
| R versions | 4.6.2, R-devel |
| Bugzilla | no prior report; checked 2026-12-26 |

## Reproduction

```r
formatC(c(1L, NA), width = 5, flag = "-+")   # "+1   " "   NA"
```

## Cause

`formatC()` (`src/library/base/R/format.R`) tests `flag == "-"` instead
of looking for `-` among the flags (trunk unchanged).

## Bugzilla and R-devel

No report.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#22` rows with note "formatC()
left-justifies NA ..." (2 rows).

## Evidence

- [run 51874124502](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51874124502) (Stage 5, PR #8)
