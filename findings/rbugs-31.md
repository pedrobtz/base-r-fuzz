# rbugs-31: Byte-compiled `switch()` differs from the interpreter's

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#31](https://github.com/pedrobtz/r-bugs/issues/31) |
| stage | 7 |
| harness | compiler_eval |
| platforms | all |
| R versions | 4.6.2, R-devel |
| Bugzilla | no prior report; related to [PR#19425](https://bugs.r-project.org/show_bug.cgi?id=19425) (CLOSED FIXED in r91159) and [PR#19118](https://bugs.r-project.org/show_bug.cgi?id=19118) (CLOSED FIXED); checked 2026-12-26 |

## Reproduction

```r
library(compiler); invisible(enableJIT(0))
f <- function(x) switch(x)
f(1e10)          # warning: 'switch' with no alternatives
cmpfun(f)(1e10)  # also: NAs introduced by coercion to integer range

f <- function(x) switch(x, a = 1, , b = 2)
f("z")           # Error: argument is missing, with no default
cmpfun(f)("z")   # 2 (switch(x, ) gives NULL)

f <- function(x) switch(x, 1, 2)
f("z")           # Error: duplicate 'switch' defaults: '1' and '2'
cmpfun(f)("z")   # Error: numeric EXPR required for 'switch' without named alternatives
```

All three differ at optimize levels 1 to 3, through `cmpfun()`,
`compile()` and the JIT, and not at level 0.

## Cause

The `SWITCH` instruction (`src/main/eval.c`) calls `asInteger()` on a
numeric selector before it checks for "no alternatives", so an out of
range double warns twice. For a character selector that matches no
name, the compiler's handler (`src/library/compiler/R/cmp.R`) jumps to
the next non-empty alternative after an empty unnamed default, where
`do_switch()` evaluates the empty argument and fails. With only
unnamed alternatives and a character selector, the instruction signals
its own error instead of `do_switch()`'s.

## Bugzilla and R-devel

No report on these. PR#19425 (fixed in r91159, 2026-12-26) changed how
the handler signals an empty alternative in a numeric switch; it does
not touch these cases, and trunk's `SWITCH` instruction is unchanged.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#31` (71 rows, `*`): the
`compiler_eval` fingerprints whose class names `switch` and whose
aspect is warnings, error, value or variables.

## Evidence

- [run 51916484081](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51916484081) (Stage 7, PR #14, first seen on every platform)
