# rbugs-16a: A call to `=` deparses without parentheses: `quote(x = 1)` and `expression(x = 1)`

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#16](https://github.com/pedrobtz/r-bugs/issues/16) |
| stage | 3 |
| harness | deparse_roundtrip |
| platforms | all |
| R versions | 4.6.2 (fixed in R-devel) |
| Bugzilla | fixed in R-devel [r90982](https://github.com/r-devel/r-svn/commit/6fa92ec00c562ce60e297c6319d94ce66573544a) ([PR#19352](https://bugs.r-project.org/show_bug.cgi?id=19352), REOPENED for a `source()` side effect); checked 2026-12-26 |

## Reproduction

```r
deparse(parse(text = "x = 1")[[1]], control = "all")   # "quote(x = 1)": an error when read back
dput(parse(text = "x = 1"))                            # expression(x = 1): a named constant
```

## Cause

`deparse2buff()` adds the parentheses only when `fnarg` is set;
`vec2buff()` and the `quote(` wrapper do not set it.

## Bugzilla and R-devel

[PR#19352](https://bugs.r-project.org/show_bug.cgi?id=19352) (Adam
Berkeš, 2026-11-20) is the same function and behaviour. Fixed in trunk
by r90982; reopened on 2026-12-11 because `source(echo = TRUE)` now
echoes `(foo = "bar")`. Not checked here whether the R-devel jobs still
show it: `known.tsv` does not separate R versions.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#16` rows with class `` call
`=` `` (the 210 rows are shared by rbugs-16a to 16f).

## Evidence

- [run 51873973033](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51873973033) (Stage 3, PR #7)
