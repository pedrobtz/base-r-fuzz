# rbugs-55: Bessel functions return 0 or Inf where the value is a normal double

| | |
| --- | --- |
| r-findings draft | [pedrobtz/r-findings#55](https://github.com/pedrobtz/r-findings/issues/55) |
| stage | 11 |
| harness | bessel |
| platforms | all |
| R versions | 4.6.2, R-devel r91153 to r91163 |
| Bugzilla | no prior report; related to [PR#2179](https://bugs.r-project.org/show_bug.cgi?id=2179) (CLOSED FIXED) and [PR#15554](https://bugs.r-project.org/show_bug.cgi?id=15554) (ASSIGNED, open); checked 2026-12-27 |

## Reproduction

```r
besselK(745, 300)          # 0;   MPFR 9.7812784307475617e-300
besselK(720, 1000)         # 0;   MPFR 6.4205871253072073e-46
besselI(713.66814648034051, 0.80525478115305305)  # Inf; MPFR 1.3067079073481811e+308
besselJ(1.068540227599442, 145.99619779037312)    # 0;   MPFR 1.5540984703047678e-294
besselI(1.2292188891649403e-05, 46.319364025257528)  # 0; MPFR 2.175998537077974e-300
besselI(4.0851256869700592e-05, 50.24674772284925, TRUE)  # 0; MPFR 2.8049739585891411e-301
besselI(100001, 0.5, TRUE)  # 0, no warning; 1 / sqrt(2 * pi * x) is 0.00126156
```

The references are MPFR's (`oracle::mp_special()`, `mp_bessel()`,
`mp_dist()`), correctly rounded at 53 bits; see
`harnesses/lib/maths.R` for how the error is measured.

## Cause

- `K_bessel()` (`src/nmath/bessel_k.c`, line 264) returns 0 with a
  warning for every x above `xmax_BESS_K` = 705.342 unscaled, the
  point where exp(-x) underflows, though K_ν(x) for large ν is far
  larger than exp(-x).
- `I_bessel()` (`src/nmath/bessel_i.c`, line 259) returns Inf for x
  above `exparg_BESS` = 709 unscaled, though I_ν(x) stays below
  DBL_MAX up to about x = 713.9 for small ν.
- For small x and large ν, `I_bessel()` (lines 482 to 490) sets
  every value below `enmten_BESS` times the sum to 0, so values down
  to about 1e-300 come out as 0 with no warning; `J_bessel()` gives 0
  in the same region, probably through a similar cut in its series
  (not traced).
- With `expon.scaled = TRUE`, `I_bessel()` (line 264) gives 0 with no
  warning for every x above `xlrg_BESS_IJ` = 1e5 (`bessel.h`), a limit
  on the length of the recursion, though the scaled value only falls as
  1 / sqrt(2 pi x). `harnesses/bessel.gen.R` stops at 1e5, so this was
  found by trying the ranges r-devel/r-oss-fuzz covers.

Lines are those of trunk r91162.

## Bugzilla and R-devel

[PR#2179](https://bugs.r-project.org/show_bug.cgi?id=2179) (2002, "underflow handling in besselK", CLOSED FIXED)
introduced returning 0 above `xmax_BESS_K`. [PR#15554](https://bugs.r-project.org/show_bug.cgi?id=15554) (2013, "bessel
function issues", ASSIGNED, open) is about other wrong values of the
same functions. Neither covers these cuts. R-devel's NEWS has no entry for it.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-findings#55`, 10 rows, platform `*`:

- `bessel: besselI scaled: zero: x above 705`
- `bessel: besselI scaled: zero: ordinary`
- `bessel: besselI: infinite: negative order`
- `bessel: besselI: infinite: order above 100`
- `bessel: besselI: infinite: x above 705`
- `bessel: besselI: zero: ordinary`
- `bessel: besselJ: zero: order above 100`
- `bessel: besselK: zero: negative order`
- `bessel: besselK: zero: order above 100`
- `bessel: besselK: zero: x above 705`

Corpus seeds: `corpus/bessel/r-findings-55-*` (10 files).

## Evidence

- [CI run 52026719172](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52026719172) and [run 52034606631](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52034606631) (fuzz.yml, budget 120 s, all eight jobs)
- [CI run 52026721953](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52026721953) (sanitised.yml): the same fingerprints on R-devel r91163 with ASan and UBSan, and no sanitizer report
- Arb, independently of MPFR, gives the same reference for every value quoted
  above (2026-12-31, `scripts/audit/`)
