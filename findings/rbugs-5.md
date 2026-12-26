# rbugs-5: Hex constants with a binary exponent of -1024 or less parse to 0

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#5](https://github.com/pedrobtz/r-bugs/issues/5) |
| stage | 2 |
| harness | decimal_parse, double_format, deparse_roundtrip |
| platforms | all |
| R versions | 4.6.2 only |
| Bugzilla | fixed in R-devel [r90993](https://github.com/r-devel/r-svn/commit/da97fedef7f2e3e99da26c4d6fd67595afde0cfb) ([PR#19342](https://bugs.r-project.org/show_bug.cgi?id=19342), CLOSED FIXED); checked 2026-12-26 |

## Reproduction

```r
as.numeric("0x1p-1074")              # 0; 4.940656e-324 expected
0x1p-1074                             # 0
as.numeric("0xeb48bf.c589ep-1033")   # 0, although the value is normal
```

## Cause

R 4.6's hex branch of `R_strtod5()` builds 2^n by squaring a `double`,
which overflows to Inf at 2^1024. On macOS and Windows `%a` writes
subnormals normalised, so `deparse(5e-324, control = "hexNumeric")` does
not round trip either.

## Bugzilla and R-devel

[PR#19342](https://bugs.r-project.org/show_bug.cgi?id=19342) (Kevin
Ushey, 2026-11-19) reports the same function and behaviour, including
the hexNumeric round trip. Fixed in trunk by r90993 ("using ldexp() in
the hexadecimal branch"), with a NEWS entry under R-devel. Not ported to
R-4-6-branch. Older:
[PR#17199](https://bugs.r-project.org/show_bug.cgi?id=17199) fixed a
narrower form in 2016.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#5` (36 rows, every platform).
R-devel jobs list them as known but not seen..

## Evidence

- [run 51865491220](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51865491220) (Stage 2, PR #5)
