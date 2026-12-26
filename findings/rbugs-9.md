# rbugs-9: `iconv(sub =)` writes the substitute into UTF-16/32 output as raw ASCII bytes

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#9](https://github.com/pedrobtz/r-bugs/issues/9) |
| stage | 4 |
| harness | utf8_iconv |
| platforms | all |
| R versions | 4.6.2, R-devel |
| Bugzilla | no prior report; checked 2026-12-26 |

## Reproduction

```r
iconv(rawToChar(as.raw(c(0x61, 0xff, 0x62))), "UTF-8", "UTF-16LE", sub = "?", toRaw = TRUE)[[1]]
# 61 00 3f 62 00: odd length, not UTF-16LE
```

## Cause

The substitute is copied into the output buffer with
`memcpy()`/`snprintf()` without conversion to `to`. `?iconv` does not
say what encoding `sub` is in, so this is a bug or a documentation gap.

## Bugzilla and R-devel

No Bugzilla report on `sub` with UTF-16/32 targets.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#9` (20 rows, `*`).

## Evidence

- [run 51866125701](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51866125701) (Stage 4, PR #6)
- [run 51865058428](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51865058428) (reproductions on all eight jobs)
- [Stage 4 write-up](https://github.com/pedrobtz/base-r-fuzz/pull/6#issuecomment-8079535342)
