# rbugs-16d: `a -> function() b` deparses as `function() b <- a`, a different expression

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#16](https://github.com/pedrobtz/r-bugs/issues/16) |
| stage | 3 |
| harness | deparse_roundtrip |
| platforms | all |
| R versions | 4.6.2, R-devel |
| Bugzilla | no prior report; checked 2026-12-26 |

## Reproduction

```r
deparse(parse(text = "a -> function() b")[[1]])   # "function() b <- a"
```

## Cause

The right-hand side is a function whose body swallows the `<-` when read
back; it needs parentheses.

## Bugzilla and R-devel

No report.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#16` rows with classes `` call
`function` ``, `` call `<-` ``.

## Evidence

- [run 51873973033](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51873973033) (Stage 3, PR #7)
