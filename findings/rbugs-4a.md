# rbugs-4a: `R_strtod` is not correctly rounded where long double is double; DBL_MAX parses to Inf

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#4](https://github.com/pedrobtz/r-bugs/issues/4) |
| stage | 2 |
| harness | decimal_parse, double_roundtrip, deparse_roundtrip, integer_parse |
| platforms | macOS arm64, Windows arm64 |
| R versions | 4.6.2, R-devel |
| Bugzilla | duplicate of [PR#19091](https://bugs.r-project.org/show_bug.cgi?id=19091) (CONFIRMED, open); checked 2026-12-26 |
| patch | [pedrobtz/r-svn#14](https://github.com/pedrobtz/r-svn/pull/14) commit 1; Bugzilla text in [reports/group-1-number-parsing.md](../reports/group-1-number-parsing.md) |

## Reproduction

```r
sprintf("%a", as.numeric("1.8000000000000003"))  # 0x1.ccccccccccccfp+0; correct ...ce
as.numeric("1.7976931348623157e+308")           # Inf on macOS arm64; DBL_MAX expected
sprintf("%a", 0.9999999999999999)               # 0x1p+0 (PR#19091's example)
```

## Cause

`R_strtod5()` in `src/main/util.c` accumulates the digits in `LDOUBLE`
and builds 10^|e| by repeated squaring. Where `long double` is `double`
(macOS arm64, Windows arm64) the accumulator rounds past 2^53 and powers
of ten past 1e22 are inexact.

## Bugzilla and R-devel

[PR#19091](https://bugs.r-project.org/show_bug.cgi?id=19091) reports the
same function and the same behaviour on macOS aarch64; comment 2
confirms Windows aarch64 and comment 6 names `R_strtod5()`'s `LDOUBLE`
loops. The drafted patch (`r-patches/rbugs4-strtod-trio.diff`, util.c
hunk) sends decimal input with more than 15 digits or |exp| > 22 to the
C library's `strtod()`. The plan in r-bugs#4 is to attach that hunk to
PR#19091 rather than file a new report. r-svn#518's digit cap
([PR#19353](https://bugs.r-project.org/show_bug.cgi?id=19353)) was never
committed.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#4` rows whose note starts
"R_strtod accumulates" (130 rows; macos-aarch64, windows-aarch64).

## Evidence

- [run 51308487895](https://github.com/pedrobtz/zufast/actions/runs/51308487895) (pedrobtz/zufast probe)
- [run 51854256183](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51854256183) (PR #2, round trip: 169 failures on Windows arm64, 167 on macOS arm64)
- [run 51862617131](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51862617131) (PR #3, patch verified with `make check-all` on both Windows architectures)
- [run 51865491220](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51865491220) (Stage 2, PR #5)
- [run 51873973033](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51873973033) (Stage 3, PR #7)
