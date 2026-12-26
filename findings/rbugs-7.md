# rbugs-7: x86_64: `R_strtod` is 1 ulp off on halfway, long and some short inputs

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#7](https://github.com/pedrobtz/r-bugs/issues/7) |
| stage | 2 |
| harness | decimal_parse |
| platforms | Linux x86_64, Windows x64 |
| R versions | 4.6.2, R-devel |
| Bugzilla | duplicate of [PR#19091](https://bugs.r-project.org/show_bug.cgi?id=19091) comment 8 (open); checked 2026-12-26 |
| patch | [pedrobtz/r-svn#14](https://github.com/pedrobtz/r-svn/pull/14) commit 2; Bugzilla text in [reports/group-1-number-parsing.md](../reports/group-1-number-parsing.md) |

## Reproduction

```r
sprintf("%a", as.numeric("15403341e229"))   # 1 ulp from 0x1.838f35ff7f677p+784 (R-devel r91149)
sprintf("%a", as.numeric("1.21918e-271"))   # 1 ulp from 0x1.07d1534e64b6fp-900 (R 4.6.2)
```

## Cause

Digits past the 19th are rounded into the 80-bit accumulator, 10^k past
10^27 is inexact, and the final conversion to double rounds a second
time.

## Bugzilla and R-devel

[PR#19091](https://bugs.r-project.org/show_bug.cgi?id=19091) comment 8
(Suharto Anggono) reports the same function and behaviour: "when `long
double` is different from `double`, incorrect rounding can also happen
because of double rounding", with an x86_64 reproducer. No separate
report exists. `?NumericConstants` promises only "one of the nearest
representable numbers", so R-core may call this documented; a short
constant like "15403341e229" is the strongest example. r-bugs#4's rule
applied on every platform would fix it.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#7` (18 rows: `1 ulp: *`,
linux-x86_64 and windows-x86_64).

## Evidence

- [run 51865491220](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51865491220) (Stage 2, PR #5)
