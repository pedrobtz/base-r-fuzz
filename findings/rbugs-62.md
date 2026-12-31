# rbugs-62: TOMS 708 far tails on the log scale are inaccurate

| | |
| --- | --- |
| r-findings draft | [pedrobtz/r-findings#62](https://github.com/pedrobtz/r-findings/issues/62) |
| stage | 11 |
| harness | distributions |
| platforms | all |
| R versions | 4.6.2, R-devel r91153 to r91163 |
| Bugzilla | no prior report; related to [PR#16332](https://bugs.r-project.org/show_bug.cgi?id=16332) (ASSIGNED, open); checked 2026-12-27 |

## Reproduction

```r
pbeta(0.944, 44644, 8.24, log.p = TRUE)   # -2525.1571465655311; MPFR -2525.1571400297048 (2.6e-9 off)
pbinom(4965, 4977, 0.69720973935909569, lower.tail = FALSE, log.p = TRUE)
  # -1728.0939472331677; MPFR -1728.0939472328103
pnbinom(18, 3299.3941464424133, 0.47715379274450243, log.p = TRUE)
  # -2343.4601700554749; MPFR -2343.4601700525932
qbeta(pbeta(0.90207236935384572, 5.8446875099704698e-06, 479.66833746433258,
            lower.tail = FALSE, log.p = TRUE),
      5.8446875099704698e-06, 479.66833746433258, lower.tail = FALSE, log.p = TRUE)
  # NaN, "NaNs produced"; the answer is 0.902
```

The references are MPFR's (`oracle::mp_special()`, `mp_bessel()`,
`mp_dist()`), correctly rounded at 53 bits; see
`harnesses/lib/maths.R` for how the error is measured.

## Cause

`pbeta()`, and through it `pbinom()`, `pnbinom()`, `pnbinom(mu =)` and
`pf()`, use TOMS 708's `bratio()` (`src/nmath/toms708.c`). Far in a
tail, with one shape parameter large, its log-scale result loses
digits: 352 to 2462 ulps in the mixed measure, past the 64 ulps the
harness allows for TOMS 708. Which of its branches loses them is not
traced, and 1.17 in the log for `pnbinom(13, mu =
2.17e5, size = 2.11e6, log.p = TRUE)`. The quantiles that invert these
tails (`qbinom()`, `qnbinom()`, `qbeta()`) then miss by one or more,
and `qbeta()` gives NaN for the input above.

Lines are those of trunk r91162.

## Bugzilla and R-devel

[PR#16332](https://bugs.r-project.org/show_bug.cgi?id=16332) (2015, "pbeta(0.555555, 1925.74, 33.7179, log=TRUE)
returns -Inf", ASSIGNED, open) is the same code; Martin Maechler's
comment there calls it "inaccurate in a vicinity". It does not cover
the discrete distributions or the quantiles. R-devel's NEWS has no entry for it.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-findings#62`, 12 rows, platform `*`:

- `distributions: pbeta: more than the tolerance: far tail`
- `distributions: pbeta: more than the tolerance: parameter above 1e5`
- `distributions: pbinom: more than the tolerance: far tail`
- `distributions: pf: more than the tolerance: parameter above 1e5`
- `distributions: pnbinom mu: more than the tolerance: parameter above 1e5`
- `distributions: pnbinom: more than the tolerance: far tail`
- `distributions: pnbinom: more than the tolerance: parameter above 1e5`
- `distributions: qbeta: NaN: parameter below 1e-3`
- `distributions: qbeta: more than the tolerance from the quantile: far tail`
- `distributions: qbinom: below the quantile: far tail`
- `distributions: qnbinom mu: below the quantile: parameter above 1e5`
- `distributions: qnbinom: below the quantile: parameter above 1e5`

Corpus seeds: `corpus/distributions/r-findings-62-*` (12 files).

## Evidence

- [CI run 52026719172](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52026719172) and [run 52034606631](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52034606631) (fuzz.yml, budget 120 s, all eight jobs)
- [CI run 52026721953](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52026721953) (sanitised.yml): the same fingerprints on R-devel r91163 with ASan and UBSan, and no sanitizer report
- Arb gives the same references for `pbeta()`, `pbinom()` and `pnbinom()`,
  and a finite log tail, -1132.64, for the `qbeta()` case (2026-12-31,
  `scripts/audit/`)
