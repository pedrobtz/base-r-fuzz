# rbugs-15a: A backslash in a name is not escaped by `deparse()`

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#15](https://github.com/pedrobtz/r-bugs/issues/15) |
| stage | 3 |
| harness | deparse_roundtrip |
| platforms | all |
| R versions | 4.6.2, R-devel |
| Bugzilla | duplicate of [PR#18769](https://bugs.r-project.org/show_bug.cgi?id=18769) (CONFIRMED, open); checked 2026-12-26 |

## Reproduction

```r
deparse(c("a\\b" = 1), backtick = TRUE)   # c(`a\b` = 1): the backslash is not escaped
```

## Cause

Names are written through `EncodeString()` without escaping backslashes.

## Bugzilla and R-devel

[PR#18769](https://bugs.r-project.org/show_bug.cgi?id=18769) (Duncan
Murdoch, 2024) reports the same function and behaviour. Tomas Kalibera
confirmed it in 2025 but doubted a fix is worth the disruption before a
reform of encoding support. A new report would only add the `backtick =
TRUE` form.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#15` rows with classes `* with
a backslash` (the 462 rows are shared by rbugs-15a to 15g).

## Evidence

- [run 51873973033](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51873973033) (Stage 3, PR #7)
