# rbugs-32: Byte code makes invisible results visible: `return()` and optimize level 1

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#32](https://github.com/pedrobtz/r-bugs/issues/32) |
| stage | 7 |
| harness | compiler_eval |
| platforms | all |
| R versions | 4.6.2, R-devel |
| Bugzilla | no prior report; related to [PR#18813](https://bugs.r-project.org/show_bug.cgi?id=18813) (UNCONFIRMED, open: visibility of `[` and `[[`); checked 2026-12-26 |

## Reproduction

```r
library(compiler); invisible(enableJIT(0))
f <- function() return(x <- 1)
withVisible(f())$visible            # FALSE
withVisible(cmpfun(f)())$visible    # TRUE (optimize 1 to 3, and the JIT)

g <- function() if (FALSE) 1
withVisible(cmpfun(g, list(optimize = 1))())$visible   # TRUE; FALSE at 0, 2, 3
```

`return(if (FALSE) 1)` and `return(switch("z", a = 1))` are visible too.
At optimize level 1, an invisible value in tail position (`if` without
`else`, `switch()` with no match, an assignment, a loop) is visible,
through `cmpfun()` and through `compile()` at top level.

## Cause

The argument of `return()` is compiled in a non-tail context, where no
`INVISIBLE` instruction is emitted. The level 1 case is in the
compiler's tail handling at that level. `?switch` documents the no-match
value as `NULL`, invisibly.

## Bugzilla and R-devel

No report on `return()` or optimize level 1. In the r-devel thread that
led to PR#18813 (October 2024), Luke Tierney calls a visibility
difference between interpreted and compiled code "a bug that ideally
should be resolved".

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#32` (148 rows, `*`): the
`compiler_eval` fingerprints with aspect `visible`.

## Evidence

- [run 51916484081](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51916484081) (Stage 7, PR #14, first seen on every platform)
