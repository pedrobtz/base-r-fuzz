# rbugs-28: Fractional `Date`: `as.POSIXct()` keeps the fraction, `as.POSIXlt()` drops it

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#28](https://github.com/pedrobtz/r-bugs/issues/28) |
| stage | 6 |
| harness | date_civil |
| platforms | all |
| R versions | 4.6.2, R-devel |
| Bugzilla | no prior report; checked 2026-12-26 |

## Reproduction

```r
d <- as.Date(0.5)
as.POSIXct(d)   # "1970-01-01 12:00:00 UTC"
as.POSIXlt(d)   # "1970-01-01 UTC"
```

## Cause

`?Dates` says a date converts to midnight UTC; `as.POSIXct.Date()`
multiplies by 86400 instead.

## Bugzilla and R-devel

No report. [PR#9196](https://bugs.r-project.org/show_bug.cgi?id=9196)
(2006) was a time zone difference between the two conversions, not
fractional days.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#28` (18 rows, `*`).

## Evidence

- [run 51875720363](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51875720363) (Stage 6, PR #9)
- [Stage 6 triage](https://github.com/pedrobtz/base-r-fuzz/pull/9#issuecomment-8081365816)
- [run 51879950980](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51879950980) (Stage 6 after rebase: all known)
