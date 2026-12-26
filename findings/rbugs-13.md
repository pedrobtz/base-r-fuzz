# rbugs-13: Linux: `nchar(allowNA = TRUE)` counts invalid UTF-8 past U+10FFFF as a character

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#13](https://github.com/pedrobtz/r-bugs/issues/13) |
| stage | 4 |
| harness | utf8_decode |
| platforms | Linux (glibc) |
| R versions | 4.6.2, R-devel |
| Bugzilla | no prior report; checked 2026-12-26 |

## Reproduction

```r
x <- rawToChar(as.raw(c(0xf4, 0x90, 0x80, 0x80)))
nchar(x, allowNA = TRUE)    # 1 on Linux; NA on macOS and Windows
validUTF8(x)                # FALSE
```

## Cause

The same `mbstowcs()` path as rbugs-12. glibc accepts sequences past
U+10FFFF, so `nchar()` disagrees with `validUTF8()` and with a marked
copy of the same bytes. R documents nothing either way.

## Bugzilla and R-devel

No report. [PR#17755](https://bugs.r-project.org/show_bug.cgi?id=17755)
(fixed 2020) was R's own UTF-8 validation, not `mbstowcs()`.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#13` (2 rows, linux-x86_64).

## Evidence

- [run 51866125701](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51866125701) (Stage 4, PR #6)
- [run 51865058428](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51865058428) (reproductions on all eight jobs)
- [Stage 4 write-up](https://github.com/pedrobtz/base-r-fuzz/pull/6#issuecomment-8079535342)
