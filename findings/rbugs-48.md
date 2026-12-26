# rbugs-48: complex power: `mycpow()` casts a NaN or huge exponent to `int`

| | |
| --- | --- |
| r-findings draft | [pedrobtz/r-findings#48](https://github.com/pedrobtz/r-findings/issues/48) |
| stage | 10 |
| harness | compiler_eval |
| platforms | all (undefined behaviour; seen with UBSan on Linux x86_64) |
| R versions | R-devel r91162 |
| Bugzilla | no prior report; checked 2026-12-26 |

## Reproduction

```r
(1+1i)^NaN    # NaN+NaNi, correctly
(2+0i)^1e10   # Inf+0i, correctly
```

On R-devel built with UBSan:

```text
complex.c:139:5: runtime error: nan is outside the range of representable values of type 'int'
    #0 in mycpow /opt/R-src/src/main/complex.c:139
    #1 in complex_binary /opt/R-src/src/main/complex.c:221
    #2 in R_binary /opt/R-src/src/main/arithmetic.c:672
    #3 in do_arith /opt/R-src/src/main/arithmetic.c:504
```

(`1e+10 is outside the range ...` for the second.) The values are right
on every platform tried, because the cast's result then fails the
comparison it feeds. The cast is still undefined behaviour (C11
6.3.1.4p1).

## Cause

`mycpow()` in `src/main/complex.c` (line 139 in trunk r91162) picks
`R_cpow_n()` for small integer exponents with

```c
} else if (yi == 0.0 && yr == (k = (int) yr) && abs(k) <= 65536)
```

The cast comes before any check of `yr`'s range, so a real exponent
that is NaN, infinite or beyond `INT_MAX` is converted out of range. A
test such as `fabs(yr) <= 65536` before the cast avoids it.

## Bugzilla and R-devel

Searches for "mycpow", "cpow", "complex power", "complex ^ NaN" and
"R_cpow_n" found nothing. Trunk r91162 has the same code. R-devel's NEWS
has no entry.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-findings#48`, 1 row for
`linux-x86_64`: `compiler_eval: sanitizer: UBSan: float-cast-overflow:
src/main/complex.c:mycpow`. Corpus seed:
`corpus/compiler_eval/r-findings-48-complex-power`, the generated
program that found it (`(NA_complex_)^` a huge exponent).

## Evidence

- [CI run 51992463029](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51992463029) (the compiler_eval job) and [run 52002786396](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52002786396)
- [CI run 52007768876](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52007768876): the reproduction above, in the build job
