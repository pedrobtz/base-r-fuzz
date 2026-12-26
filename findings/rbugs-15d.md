# rbugs-15d: A non-syntactic attribute name is backticked inside quotes: `structure(1, "`a b`" = 2)`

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
deparse(structure(1, "a b" = 2), backtick = TRUE)
# 'structure(1, "`a b`" = 2)': the attribute comes back named "`a b`"
```

## Cause

`attrEntry()` quotes a name that is already backticked.

## Bugzilla and R-devel

No report.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#15` rows with classes
`attribute named *`.

## Evidence

- [run 51873973033](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51873973033) (Stage 3, PR #7)
