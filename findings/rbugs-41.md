# rbugs-41: `round()` with negative digits gives a value that is not a multiple of 10^-digits

| | |
| --- | --- |
| r-findings draft | [pedrobtz/r-findings#41](https://github.com/pedrobtz/r-findings/issues/41) |
| stage | 9 |
| harness | round_signif |
| platforms | all |
| R versions | 4.6.2, R-devel |
| Bugzilla | no prior report; related to [PR#17668](https://bugs.r-project.org/show_bug.cgi?id=17668) (CLOSED FIXED); checked 2026-12-26 |

## Reproduction

```r
sprintf("%.17g", round(123456, -5))   # "99999.999999999985", not 1e5
sprintf("%.17g", round(3.7e15, -15))  # "3999999999999999.5", not 4e15
round(123456, -5) == 1e5              # FALSE
```

`?Round`: "Rounding to a negative number of digits means rounding to a
power of ten, so for example `round(x, digits = -2)` rounds to the
nearest hundred." Every multiple of 10^k below 2^53 is a double, so
the result can be exact. Among the harness's inputs with
`|x| < 2^52`, digits -5, -9, -11 and -15 fail (on 53 to 67%, 22%, 16%
and 67% of them); the other digits from -1 to -22 never did.

## Cause

`fround()` in `src/nmath/fround.c` (lines 64 to 69 in trunk r91162)
computes, for `dig < 0`, `pow10 = R_pow_di(10., dig)`,
which is 1/10^k rounded to a double, then `xd = i10 / pow10` and
`xu = ceil(x10) / pow10`. Dividing by the rounded 1/10^k gives a
neighbour of the multiple, not the multiple. Multiplying by
`R_pow_di(10., -dig)`, which is exact for k <= 22, would not.

## Bugzilla and R-devel

PR#17668 ("Artificial numerical error in round() causing round to even
to fail") led to R 4.0.0's algorithm, which this is; it does not cover
negative digits. Summary searches for "round negative", "round
digits" and "signif" found nothing else. Trunk r91162 has the same
code, and R-devel's NEWS has no entry.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-findings#41` (`*`), 1 row:
`round_signif: round: digits < 0: not a multiple of 10^-digits:
ordinary`. Corpus seeds: `corpus/round_signif/seed-round-123456-minus-5`
and `seed-round-minus-15`.

## Evidence

- Local runs on macOS arm64, R 4.6.2 (Stage 9, PR #24)
- [CI run 51976343958](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51976343958) (PR #24): all eight jobs
