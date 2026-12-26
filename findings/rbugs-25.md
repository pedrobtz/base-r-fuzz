# rbugs-25: `as.POSIXct(<character>)`: one time in a DST gap drops the time of day from every element

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#25](https://github.com/pedrobtz/r-bugs/issues/25) |
| stage | 6 |
| harness | posixct_zones |
| platforms | macOS, Windows |
| R versions | 4.6.2, R-devel |
| Bugzilla | duplicate of [PR#14845](https://bugs.r-project.org/show_bug.cgi?id=14845) (CLOSED FIXED, but the one reply calls it documented behaviour); checked 2026-12-26 |

## Reproduction

```r
format(as.POSIXct(c("2021-03-14 02:30:00", "2021-07-01 12:34:56"), tz = "America/New_York"), "%F %T")
# "2021-03-14 00:00:00" "2021-07-01 00:00:00"
```

## Cause

`as.POSIXlt.character()` keeps a tryFormat only if `!is.na()` holds for
every element, `is.na()` converts to POSIXct, which is NA in a DST gap,
so `"%Y-%m-%d"` wins. Linux is unaffected: glibc's `mktime()` normalises
gap times.

## Bugzilla and R-devel

[PR#14845](https://bugs.r-project.org/show_bug.cgi?id=14845) (2012) is
the same function and behaviour: on Windows a nonexistent CET time made
every element lose its time. Its only reply, from Brian Ripley, is "This
is the documented behaviour", and it was closed.
[PR#16628](https://bugs.r-project.org/show_bug.cgi?id=16628) (WONTFIX,
2015) and [PR#16431](https://bugs.r-project.org/show_bug.cgi?id=16431)
(2015) are the same fallback. Filing again is unlikely to succeed unless
it argues from the current `?as.POSIXlt` text.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#25` (96 rows, macos-aarch64,
windows-aarch64, windows-x86_64).

## Evidence

- [run 51875720363](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51875720363) (Stage 6, PR #9)
- [Stage 6 triage](https://github.com/pedrobtz/base-r-fuzz/pull/9#issuecomment-8081365816)
- [run 51879950980](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51879950980) (Stage 6 after rebase: all known)
