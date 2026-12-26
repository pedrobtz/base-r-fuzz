# rbugs-8: `iconv(toRaw = TRUE)` returns a failed raw element unchanged instead of NULL

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#8](https://github.com/pedrobtz/r-bugs/issues/8) |
| stage | 4 |
| harness | utf8_iconv |
| platforms | all |
| R versions | 4.6.2, R-devel |
| Bugzilla | no prior report; checked 2026-12-26 |

## Reproduction

```r
iconv(list(as.raw(0xff)), "UTF-8", "UTF-8", toRaw = TRUE)          # list(as.raw(0xff)); list(NULL) documented
iconv(list(charToRaw("\u20ac")), "UTF-8", "latin1", toRaw = TRUE)  # the UTF-8 bytes, returned as if latin1
```

## Cause

`do_iconv()` (`src/main/sysutils.c`) starts from `ans = duplicate(x)`
for raw-list input and never clears a failed element ("otherwise is
already NULL").

## Bugzilla and R-devel

No Bugzilla report on `toRaw` or raw input to `iconv()`. `do_iconv()`'s
2026 fixes (PR#19207, PR#19419, PR#19430) do not touch this path.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#8` (16 rows, `*`).

## Evidence

- [run 51866125701](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51866125701) (Stage 4, PR #6)
- [run 51865058428](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51865058428) (reproductions on all eight jobs)
- [Stage 4 write-up](https://github.com/pedrobtz/base-r-fuzz/pull/6#issuecomment-8079535342)
