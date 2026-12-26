# rbugs-22c: With `big.mark`, `formatC()` drops the blank of the `" "` flag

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
formatC(1234567L, flag = " ", big.mark = ",")   # "1,234,567"; " 1,234,567" expected
```

## Cause

The same `preserve.width = "individual"` code strips the leading blank.

## Bugzilla and R-devel

No report.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#22` rows with note
"prettyNum() ..." and the space flag.

## Evidence

- [run 51874124502](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51874124502) (Stage 5, PR #8)
