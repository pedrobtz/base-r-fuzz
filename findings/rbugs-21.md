# rbugs-21: `sprintf()` truncates `NA_integer_` to the precision: `"%.1d"` gives `"N"`

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#21](https://github.com/pedrobtz/r-bugs/issues/21) |
| stage | 5 |
| harness | integer_format |
| platforms | all |
| R versions | 4.6.2, R-devel |
| Bugzilla | no prior report; checked 2026-12-26 |

## Reproduction

```r
sprintf(c("%.1d", "%.0d", "%5.1x"), NA_integer_)   # "N" "" "    N"; "NA" "NA" "   NA" expected
sprintf("%.1f", NA_real_)                           # "NA"
```

## Cause

In `src/main/sprintf.c` the integer branch rewrites the conversion to
`%s` but keeps the precision; the double branch strips it.

## Bugzilla and R-devel

No report.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#21` (3 rows, `*`).

## Evidence

- [run 51874124502](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51874124502) (Stage 5, PR #8)
