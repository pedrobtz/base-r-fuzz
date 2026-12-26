# rbugs-16c: A pairlist with an empty element deparses so that `quote()` ends up in the value

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#16](https://github.com/pedrobtz/r-bugs/issues/16) |
| stage | 3 |
| harness | deparse_roundtrip |
| platforms | all |
| R versions | 4.6.2, R-devel |
| Bugzilla | no prior report; related to [PR#16686](https://bugs.r-project.org/show_bug.cgi?id=16686); checked 2026-12-26 |

## Reproduction

```r
deparse(pairlist(a = quote(expr = ), b = quote(x)), control = "all")
# "as.pairlist(alist(a = , b = quote(x)))": b reads back as the call quote(x)
```

## Cause

Inside `alist()` the elements are already unevaluated, so the `quote()`
wrapper is kept as part of the value.

## Bugzilla and R-devel

[PR#16686](https://bugs.r-project.org/show_bug.cgi?id=16686) (fixed
2016) made `alist()` with a missing argument deparse to valid syntax,
which introduced this form.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#16` rows with classes
`pairlist`, `pairlist, attributes`.

## Evidence

- [run 51873973033](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51873973033) (Stage 3, PR #7)
