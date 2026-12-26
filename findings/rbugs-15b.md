# rbugs-15b: A backtick in a vector name is not escaped, so the output does not parse

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#15](https://github.com/pedrobtz/r-bugs/issues/15) |
| stage | 3 |
| harness | deparse_roundtrip |
| platforms | all |
| R versions | 4.6.2, R-devel |
| Bugzilla | no prior report; related to [PR#18769](https://bugs.r-project.org/show_bug.cgi?id=18769) and [PR#15621](https://bugs.r-project.org/show_bug.cgi?id=15621); checked 2026-12-26 |

## Reproduction

```r
x <- 1; names(x) <- "a`b"
deparse(x, backtick = TRUE)   # "c(`a`b` = 1)": a parse error
```

## Cause

As rbugs-15a: the name is not escaped for its quote character.

## Bugzilla and R-devel

[PR#15621](https://bugs.r-project.org/show_bug.cgi?id=15621) (fixed
2014) added the ``` \` ``` escape for symbols; names in vectors were not
covered. [PR#18769](https://bugs.r-project.org/show_bug.cgi?id=18769)
comment 2 discusses escaping quotes in names along with backslashes.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#15` rows with classes `names
non-syntactic`, `attribute named non-syntactic`.

## Evidence

- [run 51873973033](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51873973033) (Stage 3, PR #7)
