# rbugs-4b: Windows: `sprintf()`/`format()` digits are wrong beyond about 15 significant digits (trio)

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#4](https://github.com/pedrobtz/r-bugs/issues/4) |
| stage | 2 |
| harness | double_format, double_roundtrip, deparse_roundtrip |
| platforms | Windows arm64, Windows x64 |
| R versions | 4.6.2, R-devel |
| Bugzilla | no prior report; checked 2026-12-26 |

## Reproduction

```r
sprintf("%.17g", 0.1)          # "0.1" on Windows arm64; "0.10000000000000001" expected
sprintf("%.0f", 2^53 - 1)      # "9007199254740992" on Windows arm64
format(0.1, digits = 17)       # "0.10000000000000000" on Windows arm64
```

## Cause

R formats doubles on Win32 with trio (`src/extra/trio/trio.c`, via
`trioremap.h` in `sprintf.c` and `printutils.c`). `TrioWriteDouble()`
scales and generates digits in `long double`, which is `double` on
aarch64, and its loops also lose digits on x64, where about 12% of
`%.17g` outputs differ.

## Bugzilla and R-devel

Searched Bugzilla summaries and comments for trio, Windows formatting,
aarch64 and `%.17g`: nothing reports trio's digit loss. Not in R-devel's
NEWS; `src/extra/trio/trio.c` has not changed since 24 June 2025
(PR#18878, long strings). The trio hunk of
`r-patches/rbugs4-strtod-trio.diff` (UCRT `__stdio_common_vsprintf` for
finite decimal conversions) passed `make check-all` on both Windows
architectures in PR #3.

Patch ready: commit 1 of
[pedrobtz/r-svn#15](https://github.com/pedrobtz/r-svn/pull/15), in
group 2, which keeps exact ties rounding to even, as trio rounded them;
the UCRT rounds them away from zero unless asked (issue #19). Its
Bugzilla text is in pedrobtz/r-findings
`2026-12/group-2-windows-formatting.md` (private).

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#4` rows whose note starts
"trio" (129 rows; windows-aarch64, windows-x86_64).

## Evidence

- [run 51308487895](https://github.com/pedrobtz/zufast/actions/runs/51308487895) (pedrobtz/zufast probe)
- [run 51862617131](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51862617131) (PR #3: unpatched x64 gets 289 of 100,000 strings wrong, arm64 77,576)
- [run 51865491220](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51865491220) (Stage 2, PR #5)
<!-- markdownlint-disable-next-line MD013 -->
- [run 51933765385](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51933765385) (PR #17: group 2's patch; patched, 0 of 100,000 `%.17g` strings differ from glibc's on either architecture)
