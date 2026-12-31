# rbugs-53: Windows: `lbeta()` is Inf or NaN for subnormal arguments

| | |
| --- | --- |
| r-findings draft | [pedrobtz/r-findings#53](https://github.com/pedrobtz/r-findings/issues/53) |
| stage | 11 |
| harness | special_functions |
| platforms | Windows x64, Windows arm64 |
| R versions | 4.6.2, R-devel r91153 to r91163 |
| Bugzilla | no prior report; checked 2026-12-27 |

## Reproduction

```r
lbeta(2.3175006415142141e-17, 4.8407667602019275e-317)   # Inf on Windows; MPFR 728.34240134940194
lbeta(1.1315871381131872e-309, 8.9286061319492553e-319)  # NaN on Windows; MPFR 732.33538437143181
```

The references are MPFR's (`oracle::mp_special()`, `mp_bessel()`,
`mp_dist()`), correctly rounded at 53 bits; see
`harnesses/lib/maths.R` for how the error is measured.

## Cause

`lbeta()` (`src/nmath/lbeta.c`, line 76) handles p = min(a, b) below
1e-306 with `lgamma(p) + (lgamma(q) - lgamma(p+q))`: the C library's
`lgamma()`, not R's `lgammafn()`, which has its own branch for this
range (`lgamma.c`, line 83: `if (y < 1e-306) return -log(y);`).

On Linux and macOS the C library's `lgamma()` is right there. On
Windows it is mingw-w64's (`mingw-w64-crt/math/lgamma.c`, from
Cephes), whose loop for x < 13 divides `z /= u` with u = x
(lines 221 to 227), so for x < 1/DBL_MAX it overflows to Inf: the
first case is Inf, and with q subnormal too, Inf - Inf is NaN.
Calling `lgammafn()` here would make R independent of the C library.

Lines are those of trunk r91162.

## Bugzilla and R-devel

No report on Bugzilla mentions `lbeta()` with tiny arguments or the C library's `lgamma()`. R-devel's NEWS has no entry for it.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-findings#53`, 4 rows, platforms `windows-aarch64`, `windows-x86_64`:

- `special_functions: lbeta: NaN: subnormal`
- `special_functions: lbeta: infinite: subnormal`

Corpus seeds: `corpus/special_functions/r-findings-53-*` (2 files).

Only the Windows jobs show these two fingerprints, so the rows are for `windows-x86_64` and `windows-aarch64`.

## Evidence

- [CI run 52026719172](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52026719172) and [run 52034606631](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52034606631) (fuzz.yml, budget 120 s): the Windows jobs only; the Linux, macOS and sanitised jobs are clean
- Arb, independently of MPFR, gives the same reference for every value quoted
  above (2026-12-31, `scripts/audit/`)
