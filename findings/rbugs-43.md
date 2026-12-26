# rbugs-43: x86_64: `sum()` and `prod()` give Inf where the double result is DBL_MAX

| | |
| --- | --- |
| r-findings draft | [pedrobtz/r-findings#43](https://github.com/pedrobtz/r-findings/issues/43) |
| stage | 9 |
| harness | accumulators |
| platforms | Linux x86_64, Windows x64 |
| R versions | 4.6.2, R-devel |
| Bugzilla | no prior report; checked 2026-12-26 |

## Reproduction

```r
sum(c(.Machine$double.xmax, 2^960))            # Inf on x86_64
sum(c(NA, .Machine$double.xmax, 2^960), na.rm = TRUE)  # Inf on x86_64
prod(c(0x1.9999999999999p+1021, 5))            # Inf on x86_64
```

All three are `.Machine$double.xmax` on macOS arm64 and Windows arm64,
where long double is double. The exact sum is DBL_MAX + 2^960, less
than half an ulp (2^970) above DBL_MAX, so it rounds to DBL_MAX; the
exact product, 0x1.ffffffffffffff4p+1023, does too. `?sum` allows the
accumulator to be wider than double, but a wider accumulator should
round to the same double or a nearer one, not to Inf.

## Cause

`rsum()` and `rprod()` in `src/main/summary.c` (lines 165 and 377 in
trunk r91162) end with

```c
if(s > DBL_MAX) *value = R_PosInf;
else if (s < -DBL_MAX) *value = R_NegInf;
else *value = (double) s;
```

On x86_64 `s` is an 80-bit long double, which can hold a value just
above DBL_MAX that `(double) s` would round to DBL_MAX; the test sends
it to Inf first. `risum()` (line 144) and `iprod()` (line 356) have the
same pattern. Converting first, `*value = (double) s;`, gives the
correctly rounded result and Inf on real overflow.

## Bugzilla and R-devel

Summary searches for "sum overflow", "sum Inf", "prod Inf", "long
double sum", "DBL_MAX" and "rsum" found only integer overflow reports
(PR#1091, PR#15283, PR#17372). Trunk r91162 has the same code, and
R-devel's NEWS has no entry.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-findings#43`, 12 rows, for
`linux-x86_64` and `windows-x86_64`: `accumulators: sum|prod: not the
long double model: beyond DBL_MAX`, and `sum na.rm|prod na.rm` with
classes `beyond DBL_MAX` and `NA, NaN or Inf` (the same bug, classed by
an NA element). Corpus seeds: `corpus/accumulators/seed-sum-past-dbl-max`,
`seed-sum-na-past-dbl-max` and `seed-prod-past-dbl-max`.

## Evidence

- [CI run 51976343958](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51976343958) (PR #24): the ubuntu-latest and windows-latest jobs, R 4.6.2 and
  R-devel; the macOS and Windows arm64 jobs give DBL_MAX
