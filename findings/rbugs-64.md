# rbugs-64: Windows x64: nmath's `pow()` calls bypass R's `powl()` workaround

| | |
| --- | --- |
| r-findings draft | [pedrobtz/r-findings#64](https://github.com/pedrobtz/r-findings/issues/64) |
| stage | 11 |
| harness | distributions |
| platforms | Windows x64 |
| R versions | 4.6.2, R-devel r91153 to r91163 |
| Bugzilla | no prior report; related to [PR#18642](https://bugs.r-project.org/show_bug.cgi?id=18642) (CLOSED FIXED) and [PR#19330](https://bugs.r-project.org/show_bug.cgi?id=19330) (CONFIRMED, open); checked 2026-12-27 |

## Reproduction

```r
dgeom(1276500, 3.5450257470870383e-05)  # MPFR 7.8789252125747883e-25 (0x3aee7ae8dadfa017)
dgeom(5196, 0.00069216187273468677)     # MPFR 1.895563999389222e-05
```

The references are MPFR's (`oracle::mp_special()`, `mp_bessel()`,
`mp_dist()`), correctly rounded at 53 bits; see
`harnesses/lib/maths.R` for how the error is measured.

## Cause

Linux, macOS and Windows arm64 give MPFR's double. Windows x64 gives
0x3aee7ae8dadcf1c0 for the first, 175703 ulps off, and is 733 ulps
off for the second. The log scale is the same on all four.

`dgeom()` calls `dbinom_raw(0, x, p, 1-p)`, which returns `pow1p(-p,
x)` (`src/nmath/dbinom.c`, line 84). `pow1p()` calls `pow(1 + x, y)`
when 1 + x is exact (line 66), as it is for these p. mingw-w64's
x86_64 `pow()` is imprecise for a base near 1 and a large exponent
(mingw-w64 bug #466). R knows: `src/gnuwin32/fixed/h/config.h`
(line 1212) defines `USE_POWL_IN_R_POW` for it, and `R_pow()` then
calls `powl()` (`src/main/arithmetic.c`, line 228). The 31 `pow()`
calls in `src/nmath` call the C library directly, so they miss the
workaround.

Lines are those of trunk r91162.

## Bugzilla and R-devel

[PR#18642](https://bugs.r-project.org/show_bug.cgi?id=18642) (2023, "dgeom accuracy", CLOSED FIXED) introduced
`pow1p()`; [PR#19330](https://bugs.r-project.org/show_bug.cgi?id=19330) (2026, CONFIRMED) is about `pow()` accuracy for
small integer powers. Neither covers nmath on Windows. R-devel's NEWS has no entry for it.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-findings#64`, 1 rows, platforms `windows-x86_64`:

- `distributions: dgeom: more than the tolerance: parameter below 1e-3`

Corpus seeds: `corpus/distributions/r-findings-64-*` (3 files).

Only the Windows x64 jobs show the fingerprint, so its row is for `windows-x86_64`.

## Evidence

- [CI run 52026719172](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52026719172) and [run 52034606631](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52034606631) (fuzz.yml, budget 120 s): the Windows x64 jobs only; the other platforms and the sanitised jobs are clean
- Arb, independently of MPFR, gives the same reference for every value quoted
  above (2026-12-31, `scripts/audit/`)
