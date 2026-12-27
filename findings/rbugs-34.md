# rbugs-34: Since R 4.6.0, `sin(-0)` is `+0` interpreted and `-0` byte-compiled

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#34](https://github.com/pedrobtz/r-bugs/issues/34) |
| stage | 7 |
| harness | compiler_eval |
| platforms | all |
| R versions | 4.6.2, R-devel (from R 4.6.0) |
| Bugzilla | no prior report; related to [PR#19286](https://bugs.r-project.org/show_bug.cgi?id=19286) (CONFIRMED, open: the same R 4.6.0 change, `exp()`); checked 2026-12-26 |

## Reproduction

```r
library(compiler); invisible(enableJIT(0))
f <- function(x) sin(x)
1 / f(-0)             # Inf: sin(-0) is +0
1 / cmpfun(f)(-0)     # -Inf
1 / sin(c(-0, -0))    # Inf Inf: the vector path, compiled or not
```

The same for `tan`, `asin`, `atan`, `sinh`, `tanh`, `asinh`, `atanh`,
`expm1` and `log1p`. IEEE 754 and C give `-0` for all of them, as R
4.5 did.

The same change also lets the two disagree on values near 0: the
wrapper returns `x` for `log1p(x)` and `expm1(x)` when `|x|` is below
its cutoff, and byte code calls the C library:

```r
f <- function(x) log1p(x)
sprintf("%a", c(f(2^-52), cmpfun(f)(2^-52)))   # 0x1p-52 0x1.fffffffffffffp-53
```

## Cause

`math1_ari()` in `src/main/arithmetic.c`, added in r89376 for R 4.6.0
("several math library functions ... are now ensured to give fully
accurate results in a small neighbourhood of special values"), returns
`res` when `x == arg`; with `arg = 0` and `res = 0` that is `+0` for
`-0`. Byte code's scalar `MATH1` instruction calls the C library
directly and keeps the sign.

## Bugzilla and R-devel

PR#19286 reports that `exp()` gives different doubles interpreted and
byte-compiled since the same change; Martin Maechler's reply says the
byte compiler not using the new code should be addressed as well. The
value differences of `log1p()` and `expm1()` are that report's for
other functions; the lost sign of `-0` is not reported there. Trunk is
unchanged.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#34` (147 rows, `*`) and
`pedrobtz/r-findings#34` (7 rows, `*`): the `compiler_eval` fingerprints
of kind `zero sign` or `value` whose class names one of these functions.
The 7 are `value: zero sign: sin`, which PR #38's fixed batch drew on
all eight jobs: `{ v3 <- -0; sin(v3) }`, whose `-0` the summary prints
as `0`.

## Evidence

- Local runs on macOS arm64, R 4.6.2 (Stage 7, PR #14)
- [run 52063948061](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52063948061)
  (PR #38: `value: zero sign: sin` on every platform, R 4.6.2 and
  R-devel; reproduced locally on macOS arm64, R 4.6.2)
