# rbugs-58: `qhyper()` and `qt()` for df < 1 lose the upper tail and the log scale

| | |
| --- | --- |
| r-findings draft | [pedrobtz/r-findings#58](https://github.com/pedrobtz/r-findings/issues/58) |
| stage | 11 |
| harness | distributions |
| platforms | all |
| R versions | 4.6.2, R-devel r91153 to r91163 |
| Bugzilla | no prior report; related to [PR#502](https://bugs.r-project.org/show_bug.cgi?id=502), [PR#6772](https://bugs.r-project.org/show_bug.cgi?id=6772), [PR#18360](https://bugs.r-project.org/show_bug.cgi?id=18360) and [PR#2991](https://bugs.r-project.org/show_bug.cgi?id=2991) (all CLOSED FIXED); checked 2026-12-27 |

## Reproduction

```r
p <- phyper(6989, 7135, 29783, 33044, lower.tail = FALSE)  # 8.8738359443983776e-200; MPFR 8.8738359443971743e-200
qhyper(p, 7135, 29783, 33044, lower.tail = FALSE)          # 6540, whose upper tail is 5.3e-12
qt(pt(180126531.3125, 0.999969482421875, lower.tail = FALSE),
   0.999969482421875, lower.tail = FALSE)                  # 180126533.91285253 (1.4e-8 off)
```

The references are MPFR's (`oracle::mp_special()`, `mp_bessel()`,
`mp_dist()`), correctly rounded at 53 bits; see
`harnesses/lib/maths.R` for how the error is measured.

## Cause

`qhyper()` (`src/nmath/qhyper.c`, line 69) converts p to the lower
tail with `p = R_DT_qIv(p)`, so an upper tail p below ε is 1 - p = 1,
and the search adds terms with `term += log(...)` against a fuzz of
1000ε, which drifts; off-by-one answers occur in the lower tail too.
`qt()` for df < 1 (`src/nmath/qt.c`, lines 59 to 67) does the same
conversion before its search, so far tails and log-scale p lose all
their digits.

Lines are those of trunk r91162.

## Bugzilla and R-devel

[PR#502](https://bugs.r-project.org/show_bug.cgi?id=502) (2000) and [PR#6772](https://bugs.r-project.org/show_bug.cgi?id=6772) (2004) are earlier `qhyper()` and
`phyper()` accuracy reports, fixed; [PR#18360](https://bugs.r-project.org/show_bug.cgi?id=18360) (2022) fixed `qt()` in
the central case on the log scale, and [PR#2991](https://bugs.r-project.org/show_bug.cgi?id=2991) (2003) a
discontinuity for df between 1.01 and 1.7. None covers this. R-devel's NEWS has no entry for it.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-findings#58`, 8 rows, platform `*`:

- `distributions: qhyper: above the quantile: far tail`
- `distributions: qhyper: above the quantile: ordinary`
- `distributions: qhyper: above the quantile: tail`
- `distributions: qhyper: below the quantile: far tail`
- `distributions: qhyper: below the quantile: ordinary`
- `distributions: qhyper: below the quantile: tail`
- `distributions: qt: more than the tolerance from the quantile: ordinary`
- `distributions: qt: more than the tolerance from the quantile: tail`

Corpus seeds: `corpus/distributions/r-findings-58-*` (8 files).

## Evidence

- [CI run 52026719172](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52026719172) and [run 52034606631](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52034606631) (fuzz.yml, budget 120 s, all eight jobs)
- [CI run 52026721953](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52026721953) (sanitised.yml): the same fingerprints on R-devel r91163 with ASan and UBSan, and no sanitizer report
- Arb confirms the case (2026-12-31, `scripts/audit/`): the upper tail at
  6540 is 5.2693e-12, and `pt()` at R's `qt()` is 1.4e-8 off p
