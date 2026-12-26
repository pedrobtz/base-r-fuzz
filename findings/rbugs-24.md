# rbugs-24: Windows: `sprintf()` applies the space flag to `%o`/`%x`/`%X`

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#24](https://github.com/pedrobtz/r-bugs/issues/24) |
| stage | 5 |
| harness | integer_format |
| platforms | Windows x64, Windows arm64 |
| R versions | 4.6.2, R-devel |
| Bugzilla | no prior report; checked 2026-12-26 |

## Reproduction

```r
sprintf("% x", 255L)   # " ff" on Windows; "ff" on Linux and macOS (C99)
```

## Cause

trio's `TrioWriteNumber()` clears `FLAGS_SHOWSIGN` for unsigned
conversions but not `FLAGS_SPACE`. Not reproduced locally (no Windows
machine); the CI artifacts show it.

## Bugzilla and R-devel

No report on trio or the space flag. Belongs with rbugs-4b's trio
report.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#24` (56 rows, windows-aarch64
and windows-x86_64).

## Evidence

- [run 51874124502](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51874124502) (Stage 5, PR #8)
