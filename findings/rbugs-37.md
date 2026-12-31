# rbugs-37: `print()` of a `compact_realseq` of more than 512 elements formats it with the wrong digits

| | |
| --- | --- |
| r-findings draft | [pedrobtz/r-findings#37](https://github.com/pedrobtz/r-findings/issues/37) |
| stage | 8 |
| harness | altrep_compare |
| platforms | all |
| R versions | 4.6.2, R-devel |
| Bugzilla | no prior report; checked 2026-12-26 |

## Reproduction

```r
x <- as.double(99999000:100000100)   # a compact_realseq
print(x[1:3] + 0, digits = 5)        # 99999000 99999001 99999002
print(x, digits = 5)                 # [1] 1e+08 1e+08 1e+08 ...
print(x + 0, digits = 5)             # [1] 99999000 99999001 99999002 ...

options(scipen = -9)
x <- as.double(1:1025)
tail(x)      # 1.02e+03 six times
tail(x + 0)  # 1.020e+03 1.021e+03 ... 1.025e+03
```

`?print.default`: `digits` is "the minimum number of significant digits
to be printed"; 99999000 is not 1e+08 to 5 digits.

## Cause

`printRealVectorS()` formats an ALTREP vector without a data pointer
through `formatRealS()` (`src/main/format.c`), which calls
`formatReal()` on each region of 512 elements and combines the results
with `if(!*d && tmpd) *d = tmpd;`: it keeps the first region's number
of digits, not the largest, and it takes the largest exponent flag
without redoing the choice between fixed and scientific notation over
the whole vector. A `compact_realseq` (from `as.double()` of a compact
integer sequence or `from:to` past the integer range) and a wrapper of
one have no data pointer until they are expanded.

## Bugzilla and R-devel

No report (searched for formatRealS, printRealVectorS, print with
ALTREP, Get_region). `formatRealS()` is the same in trunk r91162.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-findings#37` (`*`), 4 rows: the
`altrep_compare` fingerprints `print: value: value` of a
`compact_realseq`, with no edge, integer limits or past 2^53, and
`print: value: length`, where the narrower columns fit more numbers on a
line, so the output has fewer lines (corpus seed
`r-findings-37-print-length`: 147 lines against 171).

## Evidence

- Local runs on macOS arm64, R 4.6.2 (Stage 8, PR #21)
- [CI run 51937244321](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51937244321) (PR #21): all eight jobs, R 4.6.2 and R-devel
- [run 52973120199](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52973120199) (31 December): `print: value: length`
