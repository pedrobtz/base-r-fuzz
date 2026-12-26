# rbugs-15g: `deparse()` of a name with invalid bytes errors with "invalid multibyte string"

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
deparse(c(a = 1, "\xff" = 2))   # Error: invalid multibyte string
```

## Cause

Not traced; names go through a multibyte conversion that strings avoid
by escaping.

## Bugzilla and R-devel

No report. [PR#18769](https://bugs.r-project.org/show_bug.cgi?id=18769)
comment 2 mentions letting invalid bytes through as part of a possible
fix.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#15` rows with classes `*
invalid`.

## Evidence

- [run 51873973033](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51873973033) (Stage 3, PR #7)
