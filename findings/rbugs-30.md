# rbugs-30: `strtoi()` accepts C23's `0b`/`0B` prefix on Linux

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#30](https://github.com/pedrobtz/r-bugs/issues/30) |
| stage | 5 |
| harness | integer_strtoi |
| platforms | Linux x86_64 (glibc 2.38 or later, R built as C23) |
| R versions | 4.6.2, R-devel |
| Bugzilla | no prior report; checked 2026-12-26 |
| patch | [pedrobtz/r-svn#14](https://github.com/pedrobtz/r-svn/pull/14) commit 5; Bugzilla text in [reports/group-1-number-parsing.md](../reports/group-1-number-parsing.md) |

## Reproduction

```r
strtoi("0b101", 0L)   # 5 on ubuntu-26.04 (GCC 15, gnu23); NA on macOS and Windows
strtoi("0b101", 2L)   # 5
```

## Cause

R passes `strtol()` through. glibc 2.38 and later accept `0b` in bases 0
and 2 when the caller is compiled with C23 features, and GCC 15 defaults
to gnu23. `?strtoi` documents only the octal and hex prefixes.

## Bugzilla and R-devel

No report on `strtoi()` and `0b`. Check the harness's default-base
fingerprint against the exact call before filing (r-bugs#30).

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#30` (3 rows, linux-x86_64).

## Evidence

- [run 51880696131](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51880696131) (PR #7, first seen)
- [run 51897144473](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51897144473) (PR #10)
