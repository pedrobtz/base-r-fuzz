# rbugs-14d: `deparse()` of a complex number loses a `-0` part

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
x <- complex(real = -0, imaginary = 4.9e-324)
1 / Re(eval(parse(text = deparse(x, control = "exact"))))   # Inf; -Inf expected
```

## Cause

The text reads back as `(-0) + (0+4.9e-324i)`, whose real part is +0.

## Bugzilla and R-devel

No report.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#14` rows whose note ends "(a
-0 part)" (8 rows: classes `-0`, `NA and -0`, `subnormal`).

## Evidence

- [run 51873973033](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51873973033) (Stage 3, PR #7)
