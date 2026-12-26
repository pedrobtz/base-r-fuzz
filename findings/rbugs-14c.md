# rbugs-14c: `deparse(c(NA_complex_, 1i))` writes `NA`, which reads back with imaginary part 0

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
deparse(c(NA_complex_, 1i))   # "c(NA, 0+1i)"
Im(eval(parse(text = deparse(c(NA_complex_, 1i))))[1])   # 0, not NA
```

## Cause

`NA_complex_` is written as a logical `NA`, and `as.complex(NA)` has
imaginary part 0 since R 4.4.0.

## Bugzilla and R-devel

No report.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#14` rows with classes `list`,
`expression`, `complex`, `closure` (with and without attributes).

## Evidence

- [run 51873973033](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51873973033) (Stage 3, PR #7)
