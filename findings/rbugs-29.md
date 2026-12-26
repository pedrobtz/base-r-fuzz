# rbugs-29: The byte compiler folds `-0` to `0` in constants

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#29](https://github.com/pedrobtz/r-bugs/issues/29) |
| stage | 3 |
| harness | deparse_roundtrip (by accident), compiler_eval (Stage 7) |
| platforms | all |
| R versions | 4.6.2, R-devel |
| Bugzilla | duplicate of [PR#19353](https://bugs.r-project.org/show_bug.cgi?id=19353) item 2 (UNCONFIRMED, open; the maintainer's own report); checked 2026-12-26 |

## Reproduction

```r
f <- function() c(0, -0)
1 / f()                       # Inf -Inf
1 / compiler::cmpfun(f)()     # Inf  Inf
```

## Cause

`do_putconst()` (`src/main/eval.c`) matches constants with
`R_compute_identical(x, y, 16)`, so -0 reuses an earlier 0 (trunk
unchanged). `c(NaN, -NaN)` loses the sign the same way.

## Bugzilla and R-devel

[PR#19353](https://bugs.r-project.org/show_bug.cgi?id=19353) item 2 is
the same mechanism and behaviour (`-(0 * 0)` compiled), with the
`IDENT_NUM_AS_BITS` patch in r-svn#518. A comment there could add `c(0,
-0)` and the NaN sign.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#29` (189 rows, `*`), the
`compiler_eval` fingerprints of class `constant pool`: a difference
that goes away when the constants holding a zero are moved into
variables. It shows at optimize levels 1 to 3, not 0, and through the
JIT. `deparse_roundtrip` has none: its decoder builds -0 and -NaN from
their bits, and a `-0` seed replays it. In `compiler_eval`,
`corpus/compiler_eval/r-bugs-29-minus-zero` replays it.

## Evidence

- [run 51873973033](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51873973033) (Stage 3, PR #7)
