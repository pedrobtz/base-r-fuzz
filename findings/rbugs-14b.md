# rbugs-14b: `deparse()` writes a complex constant in a call as `0+1i`, which parses as a call to `+`

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#14](https://github.com/pedrobtz/r-bugs/issues/14) |
| stage | 3 |
| harness | deparse_roundtrip |
| platforms | all |
| R versions | 4.6.2, R-devel |
| Bugzilla | no prior report; checked 2026-12-26 |

## Reproduction

```r
deparse(parse(text = "f(1i)")[[1]])   # "f(0+1i)": reads back as f(`+`(0, 1i))
```

## Cause

Complex constants inside calls are written as `re+imi`, which the parser
reads as an addition.

## Bugzilla and R-devel

No report.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#14` rows with classes `call
with a complex constant*`.

## Evidence

- [run 51873973033](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51873973033) (Stage 3, PR #7)
