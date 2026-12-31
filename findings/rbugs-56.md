# rbugs-56: `besselI()` of non-integer order loses accuracy as x grows, and `besselK()` near 0

| | |
| --- | --- |
| r-findings draft | [pedrobtz/r-findings#56](https://github.com/pedrobtz/r-findings/issues/56) |
| stage | 11 |
| harness | bessel |
| platforms | all |
| R versions | 4.6.2, R-devel r91153 to r91163 |
| Bugzilla | no prior report; related to [PR#15529](https://bugs.r-project.org/show_bug.cgi?id=15529) (CLOSED FIXED); checked 2026-12-27 |

## Reproduction

```r
besselI(1000, 0.3, TRUE)   # 0.012616672408665704;  MPFR 0.012616672408666615 (525 ulps)
besselI(3000, 8.1, TRUE)   # 0.0072047304631547892; MPFR 0.0072047304631497368 (5825 ulps)
besselI(3000, 8, TRUE)     # 0.0072066643119856324; MPFR ...56298 (3 ulps)
besselK(6.9069350797567805e-13, 0.5127)  # 2118468.3256549253; MPFR 2118468.3256542063 (1544 ulps)
```

The references are MPFR's (`oracle::mp_special()`, `mp_bessel()`,
`mp_dist()`), correctly rounded at 53 bits; see
`harnesses/lib/maths.R` for how the error is measured.

## Cause

For non-integer ν, `I_bessel()` (`src/nmath/bessel_i.c`) runs the
backward recurrence and normalises it with
`sum *= gamma_cody(1 + nu) * pow(x/2, -nu)` (line 479), a sum whose
terms cancel; the relative
error grows about as x·ε, so it is hundreds of ulps at x = 1000 and
thousands at x = 3000. Integer orders take another normalisation and
stay within 3 ulps. Negative orders, through the reflection formula,
inherit the error. `K_bessel()` for x below about 1e-10 and ν near
1/2 is 1500 ulps off; the cause is not traced.

Lines are those of trunk r91162.

## Bugzilla and R-devel

[PR#15529](https://bugs.r-project.org/show_bug.cgi?id=15529) (2013, "Bessel functions less accurate than they should
be", CLOSED FIXED) fixed `cospi()` in the reflection formula; it does
not cover the normalisation. R-devel's NEWS has no entry for it.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-findings#56`, 8 rows, platform `*`:

- `bessel: besselI scaled: more than the tolerance: negative order`
- `bessel: besselI scaled: more than the tolerance: order above 100`
- `bessel: besselI scaled: more than the tolerance: ordinary`
- `bessel: besselI scaled: more than the tolerance: x above 30`
- `bessel: besselI scaled: more than the tolerance: x above 705`
- `bessel: besselK: more than the tolerance: negative order`
- `bessel: besselK: more than the tolerance: ordinary`
- `bessel: besselK scaled: more than the tolerance: ordinary` (run
  53004953079)

Corpus seeds: `corpus/bessel/r-findings-56-*` (8 files).

## Evidence

- [CI run 52026719172](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52026719172) and [run 52034606631](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52034606631) (fuzz.yml, budget 120 s, all eight jobs)
- [CI run 52026721953](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52026721953) (sanitised.yml): the same fingerprints on R-devel r91163 with ASan and UBSan, and no sanitizer report
- Arb, independently of MPFR, gives the same reference for every value quoted
  above (2026-12-31, `scripts/audit/`)
