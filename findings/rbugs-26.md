# rbugs-26: `format(<POSIXct>, "%s")` counts from the session time zone, not the object's

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#26](https://github.com/pedrobtz/r-bugs/issues/26) |
| stage | 6 |
| harness | posixct_zones |
| platforms | all |
| R versions | 4.6.2, R-devel |
| Bugzilla | no prior report; checked 2026-12-26 |

## Reproduction

```r
Sys.setenv(TZ = "Asia/Kolkata")
format(.POSIXct(0, tz = "UTC"), "%s")      # "-19800"; "0" expected
format(.POSIXct(0, tz = "UTC"), "%s %z")   # "0 +0000"
```

## Cause

`do_formatPOSIXlt()` sets TZ only when the format contains `%Z` or `%z`,
and `%s` calls `R_mktime()` in the session zone.

## Bugzilla and R-devel

No report on `%s`.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#26` (4 rows, `*`).

## Evidence

- [run 51875720363](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51875720363) (Stage 6, PR #9)
- [Stage 6 triage](https://github.com/pedrobtz/base-r-fuzz/pull/9#issuecomment-8081365816)
- [run 51879950980](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51879950980) (Stage 6 after rebase: all known)
