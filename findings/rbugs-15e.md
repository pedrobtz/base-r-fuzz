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

Stage 9 (PR #24) added the class `character: latin1` on Windows x64 and
arm64, 12 rows. A latin1 string from zufuzz's generator held 0x90, a
byte CP1252 leaves undefined; Windows translated it to U+0090, which
`deparse()` writes as `\u0090` next to the octal escapes of the
string's control characters:

```r
deparse(intToUtf8(c(0x18, 0x11, 0xd4, 0x90)))  # "\030\021Ô\u0090": the same parse error
```

macOS and Linux translate the byte to the text `<90>`, so the string
round trips there. `?Encoding` leaves these bytes to the system.

## Evidence

- [run 51873973033](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51873973033) (Stage 3, PR #7)
- [run 51981330294](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51981330294) (Stage 9, PR #24): the four Windows jobs, class `character: latin1`
