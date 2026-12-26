# rbugs-15e: `deparse()` mixes `\u` and octal escapes in one string, which the parser refuses

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#15](https://github.com/pedrobtz/r-bugs/issues/15) |
| stage | 3 |
| harness | deparse_roundtrip |
| platforms | all |
| R versions | 4.6.2, R-devel |
| Bugzilla | no prior report; checked 2026-12-26 |

## Reproduction

```r
deparse(intToUtf8(c(0x5fe, 4)))   # "\u05fe\004": parse error "mixing Unicode and octal/hex escapes"
```

## Cause

`EncodeString()` picks the escape per character, the parser forbids
mixing them in one string.

## Bugzilla and R-devel

No report.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#15` rows with classes
`native*` and string classes.

## Evidence

- [run 51873973033](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51873973033) (Stage 3, PR #7)
