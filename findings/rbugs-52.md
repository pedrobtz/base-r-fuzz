# rbugs-52: `gamma()` and `beta()` give Inf, NaN or 0 at the edges of their range

| | |
| --- | --- |
| r-findings draft | [pedrobtz/r-findings#52](https://github.com/pedrobtz/r-findings/issues/52) |
| stage | 11 |
| harness | special_functions |
| platforms | all |
| R versions | 4.6.2, R-devel r91153 to r91163 |
| Bugzilla | no prior report; related to [PR#15075](https://bugs.r-project.org/show_bug.cgi?id=15075) (CLOSED FIXED); checked 2026-12-27 |

## Reproduction

```r
gamma(1e-308)          # Inf, "value out of range in 'gammafn'"; MPFR 1e308
gamma(-171.0001)       # 0;   MPFR 8.0537561394733233e-306
beta(9.8822335302829742, 1.5725689049818871e-308)  # Inf; MPFR 6.3590218325696709e+307
beta(2.569141358374482e-322, 1.1562197958571211e-313)  # NaN, "NaNs produced"; MPFR Inf
```

The references are MPFR's (`oracle::mp_special()`, `mp_bessel()`,
`mp_dist()`), correctly rounded at 53 bits; see
`harnesses/lib/maths.R` for how the error is measured.

## Cause

`gammafn()` (`src/nmath/gamma.c`) returns ±Inf with a range warning
when |x| is below `xsml` = 2.2474362225598545e-308 (line 156), although
Γ(x) ≈ 1/x is finite for x down to 1/DBL_MAX ≈ 5.56e-309, and returns
0 for every x below `xmin` ≈ -170.5674972726612 (line 186: `if (x <
xmin) return 0.`), although near each negative integer |Γ(x)| is far
larger: Γ(-171.0001) is 8.05e-306, a normal double.

`beta()` (`src/nmath/beta.c`) for a + b below `xmax` ≈ 171.61 computes
`(1 / gammafn(a+b)) * gammafn(a) * gammafn(b)` (line 80). With a
subnormal argument one factor is Inf (above), so a finite beta is
Inf; with two, Inf / Inf gives NaN where the true value is Inf. The
comment above line 80 says the order avoids overflow, which holds
only for arguments of at least `xsml`.

Lines are those of trunk r91162.

## Bugzilla and R-devel

[PR#15075](https://bugs.r-project.org/show_bug.cgi?id=15075) (2012, "Inf value returned by beta function", CLOSED FIXED)
reordered the product to its present form; it did not cover subnormal
arguments. No report covers `gammafn()`'s `xsml` or `xmin` cuts. R-devel's NEWS has no entry for it.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-findings#52`, 4 rows, platform `*`:

- `special_functions: beta: NaN: subnormal`
- `special_functions: beta: infinite: subnormal`
- `special_functions: gamma: infinite: subnormal`
- `special_functions: gamma: zero: below -170.6`

Corpus seeds: `corpus/special_functions/r-findings-52-*` (4 files).

## Evidence

- [CI run 52026719172](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52026719172) and [run 52034606631](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52034606631) (fuzz.yml, budget 120 s, all eight jobs)
- [CI run 52026721953](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52026721953) (sanitised.yml): the same fingerprints on R-devel r91163 with ASan and UBSan, and no sanitizer report
- Arb, independently of MPFR, gives the same reference for every value quoted
  above (2026-12-31, `scripts/audit/`)
