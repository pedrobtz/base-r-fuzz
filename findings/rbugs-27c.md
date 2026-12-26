# rbugs-27c: `format(<POSIXct>, digits = n)` prints trailing zeros

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#27](https://github.com/pedrobtz/r-bugs/issues/27) |
| stage | 6 |
| harness | posixct_utc |
| platforms | all |
| R versions | 4.6.2, R-devel |
| Bugzilla | no prior report; related to [PR#17221](https://bugs.r-project.org/show_bug.cgi?id=17221); checked 2026-12-26 |

## Reproduction

```r
format(.POSIXct(1.001, tz = "UTC"), digits = 3)   # "1970-01-01 00:00:01.000"
```

## Cause

`useDig()` picks the digit count with a 1e-6 tolerance, and the C code
then truncates the stored value. `?strptime` promises no extra trailing
zeros.

## Bugzilla and R-devel

[PR#17221](https://bugs.r-project.org/show_bug.cgi?id=17221) (closed as
documented, 2017) was the truncation of `%OSn`; this is the digit count
chosen around it.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#27` rows with note
"format(digits =) prints trailing zeros" (18 rows).

## Evidence

- [run 51875720363](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51875720363) (Stage 6, PR #9)
- [Stage 6 triage](https://github.com/pedrobtz/base-r-fuzz/pull/9#issuecomment-8081365816)
- [run 51879950980](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51879950980) (Stage 6 after rebase: all known)
