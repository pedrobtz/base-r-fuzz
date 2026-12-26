# rbugs-15f: `deparse()` writes `\u` escapes inside backticks, which the parser refuses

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
deparse(as.name(intToUtf8(0x5f7)), backtick = TRUE)
# "`\u05f7`": parse() says "\uxxxx sequences not supported inside backticks"
```

## Cause

Symbols are escaped like strings, but the parser accepts no `\u` escape
in a backticked name. Formals are affected too.

## Bugzilla and R-devel

No report.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#15` rows with classes `symbol
*` and `call function *`.

## Evidence

- [run 51873973033](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51873973033) (Stage 3, PR #7)
