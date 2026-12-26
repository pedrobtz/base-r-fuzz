# rbugs-4c: Windows arm64: `sprintf("%a", DBL_MAX)` writes `0x0.fffffffffffff8p+1024`

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#4](https://github.com/pedrobtz/r-bugs/issues/4) |
| stage | 2 |
| harness | none (found while checking the patch in PR #3) |
| platforms | Windows arm64 |
| R versions | R-devel r91158 |
| Bugzilla | no prior report; checked 2026-12-26 |

## Reproduction

```r
sprintf("%a", .Machine$double.xmax)   # "0x0.fffffffffffff8p+1024"; C wants "0x1.fffffffffffffp+1023"
```

## Cause

trio's `%a` path on aarch64. The value is right, but C requires a
nonzero leading digit for normal numbers. Cosmetic; to be one line in
the trio report.

## Bugzilla and R-devel

No Bugzilla report mentions trio or `%a` output on Windows.

## Fingerprints

In `findings/known.tsv`: none: no harness checks the form of `%a`
output, only its value.

## Evidence

- [run 51862617131](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51862617131) (PR #3)
