# rbugs-33: Byte-compiled `log(x, base)` fails on a missing `base` that the interpreter ignores

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#33](https://github.com/pedrobtz/r-bugs/issues/33) |
| stage | 7 |
| harness | compiler_eval |
| platforms | all |
| R versions | 4.6.2, R-devel |
| Bugzilla | no prior report; checked 2026-12-26 |

## Reproduction

```r
library(compiler); invisible(enableJIT(0))
f <- function(x, b) log(x, b)
f(2)             # 0.6931472: the missing b is taken as base's default
cmpfun(f)(2)     # Error: argument "b" is missing, with no default
```

The same at optimize levels 1 to 3 and through the JIT, not at level 0.
Other inlined functions given a missing formal (`round`, `signif`,
`rep`, `c`, `sum`, `[`) behave the same both ways.

## Cause

`do_log()` is a special that sees the missing argument and uses the
default base. The compiler inlines `log(x, base)` as the `LOGBASE`
instruction, which evaluates `b` first.

## Bugzilla and R-devel

No report. Trunk's `LOGBASE` and the compiler's `log` handler are
unchanged.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#33` (28 rows, `*`): the
`compiler_eval` fingerprints whose class names `log` and `argument
missing`.

## Evidence

- Local runs on macOS arm64, R 4.6.2 (Stage 7, PR #14)
