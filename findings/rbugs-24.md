# rbugs-24: Windows: `sprintf()` applies the space flag to `%o`/`%x`/`%X`

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#24](https://github.com/pedrobtz/r-bugs/issues/24) |
| stage | 5 |
| harness | integer_format |
| platforms | Windows x64, Windows arm64 |
| R versions | 4.6.2, R-devel |
| Bugzilla | no prior report; checked 2026-12-26 |

## Reproduction

```r
sprintf("% x", 255L)   # " ff" on Windows; "ff" on Linux and macOS (C99)
```

## Cause

trio's `TrioWriteNumber()` clears `FLAGS_SHOWSIGN` for unsigned
conversions but not `FLAGS_SPACE`. Reproduced with `trio.c` compiled on
its own on macOS, for arm64 and x86_64: 98,506 of 301,056 integer
conversions (every flag, width 0 to 12, precision none and 0 to 12, on
twelve values) differed from the C library with the space flag. The
remaining differences were rbugs-24b.

## Bugzilla and R-devel

No report on trio or the space flag. Belongs with rbugs-4b's trio
report. Patch ready: commit 3 of
[pedrobtz/r-svn#15](https://github.com/pedrobtz/r-svn/pull/15), in
group 2; its Bugzilla text is in pedrobtz/r-findings
`2026-12/group-2-windows-formatting.md` (private).

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#24` (56 rows, windows-aarch64
and windows-x86_64).

## Evidence

- [run 51874124502](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51874124502) (Stage 5, PR #8)
<!-- markdownlint-disable-next-line MD013 -->
- [run 51933765385](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51933765385) (PR #17: group 2's patch; none of rbugs-24's fingerprints on the patched builds)
