# rbugs-12: Windows: `nchar()` counts a character outside the BMP as 2 in native strings

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#12](https://github.com/pedrobtz/r-bugs/issues/12) |
| stage | 4 |
| harness | utf8_decode |
| platforms | Windows x64, Windows arm64 |
| R versions | 4.6.2, R-devel |
| Bugzilla | no prior report; related to [PR#19119](https://bugs.r-project.org/show_bug.cgi?id=19119); checked 2026-12-26 |

## Reproduction

```r
x <- rawToChar(as.raw(c(0xf0, 0x9f, 0x98, 0x84)))   # U+1F604, native (UTF-8 since R 4.2)
nchar(x)                    # 2 on Windows; 1 elsewhere
Encoding(x) <- "UTF-8"; nchar(x)   # 1
```

## Cause

`R_nchar()` counts native strings with `mbstowcs(NULL, ...)`
(`src/main/character.c`, unchanged in trunk), and Windows' `wchar_t` is
UTF-16. Text from `readLines()` is affected.

## Bugzilla and R-devel

[PR#19119](https://bugs.r-project.org/show_bug.cgi?id=19119) (NEW)
reports the same `mbstowcs()` cause in `writeChar()`; it names `nchar()`
only as the reference. No report covers `nchar()` itself.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#12` (12 rows, windows-aarch64
and windows-x86_64).

## Evidence

- [run 51866125701](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51866125701) (Stage 4, PR #6)
- [run 51865058428](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51865058428) (reproductions on all eight jobs)
- [Stage 4 write-up](https://github.com/pedrobtz/base-r-fuzz/pull/6#issuecomment-8079535342)
