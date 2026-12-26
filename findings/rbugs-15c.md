# rbugs-15c: A carriage return in a name comes back from `dput()`/`dget()` as a line feed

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
x <- 1; names(x) <- "a\rb"
f <- tempfile(); dput(x, f); names(dget(f)) == "a\rb"   # FALSE: "a\nb"
```

## Cause

The name is written with a literal CR inside backticks, and reading the
file back in text mode turns it into LF.

## Bugzilla and R-devel

No report.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#15` rows with classes `*
non-printable`.

## Evidence

- [run 51873973033](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51873973033) (Stage 3, PR #7)
