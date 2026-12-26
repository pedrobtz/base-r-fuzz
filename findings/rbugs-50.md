# rbugs-50: integer multiplication overflows `int` in `R_integer_times()` before it is checked

| | |
| --- | --- |
| r-findings draft | [pedrobtz/r-findings#50](https://github.com/pedrobtz/r-findings/issues/50) |
| stage | 10 |
| harness | integer_arith, compiler_eval |
| platforms | all (undefined behaviour; seen with UBSan on Linux x86_64) |
| R versions | R-devel r91162 |
| Bugzilla | duplicate of [PR#19096](https://bugs.r-project.org/show_bug.cgi?id=19096) (NEW, open); the patch of [PR#19051](https://bugs.r-project.org/show_bug.cgi?id=19051) also replaces this code; checked 2026-12-26 |

## Reproduction

```r
46341L * 46341L   # NA with "NAs produced by integer overflow", correctly
```

On R-devel built with UBSan:

```text
arithmetic.c:358:6: runtime error: signed integer overflow: 46341 * 46341 cannot be represented in type 'int'
    #0 in R_integer_times /opt/R-src/src/main/arithmetic.c:358
    #1 in do_arith /opt/R-src/src/main/arithmetic.c:471
    #2 in Rf_eval /opt/R-src/src/main/eval.c:1262
```

## Cause

`R_integer_times()` in `src/main/arithmetic.c` (line 358 in trunk
r91162) multiplies in `int` and then checks the product against the
product in double:

```c
int z = x * y;  // UBSAN will warn if this overflows (happens in bda)
if (GOODIPROD(x, y, z) && z != NA_INTEGER)
```

Signed overflow is undefined (C11 6.5p5), and R's own comment says so.
It is recorded as a bug, not as a documented exclusion, because a
Bugzilla report about it is open.

## Bugzilla and R-devel

PR#19096, "Update handling of overflow in integer operations"
(2026-06-30, NEW), reports exactly this, with patches using
`__builtin_mul_overflow` or a 64-bit product. PR#19051's patch
multiplies in `long long`. Neither is applied in trunk r91162, and
R-devel's NEWS has no entry.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-findings#50`, 2 rows for
`linux-x86_64`: `integer_arith: sanitizer: UBSan:
signed-integer-overflow: src/main/arithmetic.c:R_integer_times` and the
same for `compiler_eval`. Corpus seed: the existing
`corpus/integer_arith/seed-46341-squared`.

## Evidence

- [CI run 51992463029](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51992463029) (the integer_arith job, 21 inputs, and the compiler_eval job) and [run 52002786396](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52002786396)
- [CI run 52007768876](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52007768876): the reproduction above, in the build job
