# rbugs-19: arm64: `as.integer("NaN")` is 0 instead of NA

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#19](https://github.com/pedrobtz/r-bugs/issues/19) |
| stage | 5 |
| harness | integer_parse |
| platforms | macOS arm64, Windows arm64 |
| R versions | 4.6.2, R-devel |
| Bugzilla | no prior report; checked 2026-12-26 |

## Reproduction

```r
as.integer(c("NaN", "-nan"))     # 0 0 on arm64; NA elsewhere
as.integer(NaN)                  # NA (correct)
```

## Cause

`IntegerFromString()` in `src/main/coerce.c` casts with `(int) xdouble`
and has no `ISNAN()` check (still so in trunk). The cast is undefined in
C: arm64 gives 0, x86_64 gives INT_MIN, which is NA_integer_ by luck.

## Bugzilla and R-devel

No report on `IntegerFromString()` or `as.integer("NaN")`.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#19` (2 rows, macos-aarch64 and
windows-aarch64).

## Evidence

- [run 51874124502](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51874124502) (Stage 5, PR #8)
