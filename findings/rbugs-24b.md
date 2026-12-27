# rbugs-24b: Windows: `sprintf("%-#.3o", 1L)` writes `"0001"`

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-findings#24](https://github.com/pedrobtz/r-findings/issues/24) |
| stage | 5 |
| harness | integer_format |
| platforms | Windows x64, Windows arm64 |
| R versions | 4.6.2, R-devel |
| Bugzilla | no prior report; checked 2026-12-26 |

## Reproduction

```r
sprintf("%-#.3o", 1L)   # "0001" on Windows; "001" on Linux and macOS (C99)
sprintf("%-#.2o", 1L)   # "001" on Windows; "01"
```

## Cause

For `%#o`, C99 increases the precision only where needed to make the
first digit a zero. trio's `TrioWriteNumber()` decided whether to write
that 0 from `count`, the number of zeros the precision adds, but sets
`count` to 0 when left adjusting. So with `-` it wrote the 0 in front of
the precision's zeros as well.

Found while checking rbugs-24's fix, with trio built on its own for
arm64 and for x86_64 under Rosetta 2: of every combination of the flags
`-+ #0`, widths 0 to 12 and precisions none and 0 to 12 for `%d`, `%i`,
`%o`, `%x` and `%X` on twelve values, 6,272 of 301,056 outputs still
differed from the C library once the space flag was fixed, all of them
this.

## Bugzilla and R-devel

No report on trio's flags. Fixed by commit 4 of
[pedrobtz/r-svn#15](https://github.com/pedrobtz/r-svn/pull/15), in
group 2; its Bugzilla text is in pedrobtz/r-findings
`2026-12/group-2-windows-formatting.md` (private).

## Fingerprints

In `findings/known.tsv`: shares `pedrobtz/r-bugs#24`'s rows with
rbugs-24, since `integer_format` reports both as a `%o` mismatch.

## Evidence

<!-- markdownlint-disable MD013 -->
- [run 51874124502](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51874124502) (Stage 5, PR #8)
- [run 51933765385](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51933765385) (PR #17: group 2's patch; none of these fingerprints on the patched builds)
<!-- markdownlint-enable MD013 -->
