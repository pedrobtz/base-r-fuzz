# rbugs-6: Decimal strings with very many digits give NaN for representable values

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#6](https://github.com/pedrobtz/r-bugs/issues/6) |
| stage | 2 |
| harness | decimal_parse |
| platforms | all |
| R versions | 4.6.2, R-devel |
| Bugzilla | duplicate of [PR#19353](https://bugs.r-project.org/show_bug.cgi?id=19353) item 1 (UNCONFIRMED, open; the maintainer's own report); checked 2026-12-26 |
| patch | [pedrobtz/r-svn#14](https://github.com/pedrobtz/r-svn/pull/14) commit 3; Bugzilla text in [reports/group-1-number-parsing.md](../reports/group-1-number-parsing.md) |

## Reproduction

```r
as.numeric(paste0("1", strrep("0", 400), "e-400"))    # NaN on macOS arm64; 1 expected
as.numeric(paste0("1", strrep("0", 5000), "e-5000"))  # NaN on x86_64
```

## Cause

`R_strtod5()` accumulates every digit before scaling. The accumulator
overflows to Inf, the scale factor underflows to 0, and Inf * 0 is NaN.

## Bugzilla and R-devel

[PR#19353](https://bugs.r-project.org/show_bug.cgi?id=19353) item 1 is
the same function and behaviour, with the patch in r-svn#518 (digit cap,
never committed).
[PR#19091](https://bugs.r-project.org/show_bug.cgi?id=19091) comment 14
cross-links it.
[PR#15976](https://bugs.r-project.org/show_bug.cgi?id=15976) (fixed
2014) was the same Inf * 0 for a large exponent on 0. r-bugs#4's draft
fix cures this only where long double is double.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#6` (6 rows: `NaN: 309+
digits`, and `more than 1 ulp: 309+ digits` on x86_64).

## Evidence

- [run 51865491220](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51865491220) (Stage 2, PR #5)
