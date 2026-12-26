# rbugs-16b: A named raw vector deparses as `as.raw(c(a = 0x01))`, which loses the names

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
x <- as.raw(1); names(x) <- "a"
deparse(x)                            # "as.raw(c(a = 0x01))"
names(eval(parse(text = deparse(x)))) # NULL
```

## Cause

`as.raw()` drops names, so they have to go outside it.

## Bugzilla and R-devel

No report. [PR#15369](https://bugs.r-project.org/show_bug.cgi?id=15369)
(2013) made raw vectors deparse at all.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#16` rows with classes `names
*`.

## Evidence

- [run 51873973033](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51873973033) (Stage 3, PR #7)
