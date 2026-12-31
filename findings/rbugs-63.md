# rbugs-63: `qgamma()` and `qchisq()` stop after one Newton step

| | |
| --- | --- |
| r-findings draft | [pedrobtz/r-findings#63](https://github.com/pedrobtz/r-findings/issues/63) |
| stage | 11 |
| harness | distributions |
| platforms | all |
| R versions | 4.6.2, R-devel r91153 to r91163 |
| Bugzilla | no prior report; related to [PR#2214](https://bugs.r-project.org/show_bug.cgi?id=2214), [PR#11030](https://bugs.r-project.org/show_bug.cgi?id=11030) and [PR#12324](https://bugs.r-project.org/show_bug.cgi?id=12324) (all CLOSED FIXED); checked 2026-12-27 |

## Reproduction

```r
qchisq(pchisq(66.30832601711154, 3, lower.tail = FALSE), 3, lower.tail = FALSE)
  # 66.308326017830737 (1e-11 off)
```

The references are MPFR's (`oracle::mp_special()`, `mp_bessel()`,
`mp_dist()`), correctly rounded at 53 bits; see
`harnesses/lib/maths.R` for how the error is measured.

## Cause

`qgamma()` (`src/nmath/qgamma.c`) refines AS 91's approximation to
AS 91's own tolerance, then takes `max_it_Newton` Newton steps on
`pgamma()`: 1 (line 136), raised to 7 only for a shape below 1e-10
(line 156). One step can leave a relative error of about 1e-11, far
past the 64 ulps the harness allows (the `EPS_N` target). The
fingerprints include `qgamma` with a shape below 1e-3, where the start
is worse.

Lines are those of trunk r91162.

## Bugzilla and R-devel

[PR#2214](https://bugs.r-project.org/show_bug.cgi?id=2214) (2002), [PR#11030](https://bugs.r-project.org/show_bug.cgi?id=11030) (2008) and [PR#12324](https://bugs.r-project.org/show_bug.cgi?id=12324) (2008) are
earlier `qgamma()` accuracy reports, all fixed; this case remains. R-devel's NEWS has no entry for it.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-findings#63`, 3 rows, platform `*`:

- `distributions: qchisq: more than the tolerance from the quantile: ordinary`
- `distributions: qgamma: more than the tolerance from the quantile: ordinary`
- `distributions: qgamma: more than the tolerance from the quantile: parameter below 1e-3`

Corpus seeds: `corpus/distributions/r-findings-63-*` (3 files).

## Evidence

- [CI run 52026719172](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52026719172) and [run 52034606631](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52034606631) (fuzz.yml, budget 120 s, all eight jobs)
- [CI run 52026721953](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52026721953) (sanitised.yml): the same fingerprints on R-devel r91163 with ASan and UBSan, and no sanitizer report
- Arb confirms the case (2026-12-31, `scripts/audit/`): the upper tail at
  R's quantile is 3.5e-10 off p, relatively
