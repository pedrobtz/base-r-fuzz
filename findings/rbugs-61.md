# rbugs-61: `dnbinom(mu =)` and `dhyper()`/`phyper()` are hundreds to millions of ulps off

| | |
| --- | --- |
| r-findings draft | [pedrobtz/r-findings#61](https://github.com/pedrobtz/r-findings/issues/61) |
| stage | 11 |
| harness | distributions |
| platforms | all |
| R versions | 4.6.2, R-devel r91153 to r91163 |
| Bugzilla | no prior report; checked 2026-12-27 |

## Reproduction

```r
dnbinom(2, size = 409824584.875, mu = 1)   # 0.18393972139503745; MPFR 0.18393972036130843 (3.7e7 ulps)
dhyper(2418, 2418, 1757, 4174)             # 0.42083832335332066; MPFR 0.42083832335329341 (491 ulps)
```

The references are MPFR's (`oracle::mp_special()`, `mp_bessel()`,
`mp_dist()`), correctly rounded at 53 bits; see
`harnesses/lib/maths.R` for how the error is measured.

## Cause

`dnbinom_mu()` (`src/nmath/dnbinom.c`) for x < 1e-10·size uses a
two-term formula (line 98), whose own FIXME says "1e-8 shows
problem"; it is 3.7e7 ulps off here. Its other branch (line 111)
passes `size/(size+mu)`, rounded, to `dbinom_raw()`, which raises it
to the power size, about 200 ulps. `dhyper()` (`src/nmath/dhyper.c`,
line 67) sets `p = n/(r+b)`, rounded, and the three `dbinom_raw()`
factors raise it and 1 - p to the counts, 500 to 2000 ulps; `phyper()`
sums `dhyper()` terms and inherits it.

Lines are those of trunk r91162.

## Bugzilla and R-devel

No report on Bugzilla covers these two formulas. R-devel's NEWS has no entry for it.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-findings#61`, 7 rows, platform `*`:

- `distributions: dhyper: more than the tolerance: ordinary`
- `distributions: dhyper: more than the tolerance: tail`
- `distributions: dnbinom mu: more than the tolerance: ordinary`
- `distributions: dnbinom mu: more than the tolerance: parameter above 1e5`
- `distributions: dnbinom mu: more than the tolerance: tail`
- `distributions: phyper: more than the tolerance: ordinary`
- `distributions: phyper: more than the tolerance: tail`

Corpus seeds: `corpus/distributions/r-findings-61-*` (7 files).

## Evidence

- [CI run 52026719172](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52026719172) and [run 52034606631](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52034606631) (fuzz.yml, budget 120 s, all eight jobs)
- [CI run 52026721953](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52026721953) (sanitised.yml): the same fingerprints on R-devel r91163 with ASan and UBSan, and no sanitizer report
- Arb, independently of MPFR, gives the same reference for every value quoted
  above (2026-12-31, `scripts/audit/`)
