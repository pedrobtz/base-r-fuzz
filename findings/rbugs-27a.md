# rbugs-27a: `as.character(<POSIXct>)` rounds to second 60 without carrying

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#27](https://github.com/pedrobtz/r-bugs/issues/27) |
| stage | 6 |
| harness | posixct_utc |
| platforms | all |
| R versions | 4.6.2, R-devel |
| Bugzilla | no prior report; checked 2026-12-26 |

## Reproduction

```r
as.character(.POSIXct(59.9999997, tz = "UTC"))   # "1970-01-01 00:00:60"
```

## Cause

`as.character.POSIXt()` rounds `sec` to 6 digits without carrying into
the minute.

## Bugzilla and R-devel

No report.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#27` rows with note
"as.character() rounds sec to 60 ..." (18 rows).

## Evidence

- [run 51875720363](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51875720363) (Stage 6, PR #9)
- [Stage 6 triage](https://github.com/pedrobtz/base-r-fuzz/pull/9#issuecomment-8081365816)
- [run 51879950980](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51879950980) (Stage 6 after rebase: all known)
