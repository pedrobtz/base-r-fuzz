# rbugs-14a: `deparse()` of a complex number with an NA part loses the other part's digits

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
deparse(complex(real = 123.456, imaginary = NA), control = "all")
# "complex(real=123, imaginary=NA)": 123.456 is lost, also with "digits17"
```

## Cause

Not traced. `?.deparseOpts` sends complex numbers with a non-finite part
to 15 significant digits, but an infinite part keeps its digits and only
an NA part loses them.

## Bugzilla and R-devel

No report. [PR#15534](https://bugs.r-project.org/show_bug.cgi?id=15534)
(2013) and [PR#16752](https://bugs.r-project.org/show_bug.cgi?id=16752)
(2016) fixed other complex deparse syntax, both closed.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#14` rows with classes `NA and
*` (the 98 rows are shared by rbugs-14a to 14d).

## Evidence

- [run 51873973033](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51873973033) (Stage 3, PR #7)
