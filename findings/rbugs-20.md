# rbugs-20: `R_strtod`'s hex branch accepts strings with no hex digits or two points

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#20](https://github.com/pedrobtz/r-bugs/issues/20) |
| stage | 5 |
| harness | integer_parse |
| platforms | all |
| R versions | 4.6.2, R-devel |
| Bugzilla | no prior report; related to [PR#18805](https://bugs.r-project.org/show_bug.cgi?id=18805) and [PR#18819](https://bugs.r-project.org/show_bug.cgi?id=18819); checked 2026-12-26 |
| patch | [pedrobtz/r-svn#14](https://github.com/pedrobtz/r-svn/pull/14) commit 4; Bugzilla text in [reports/group-1-number-parsing.md](../reports/group-1-number-parsing.md) |

## Reproduction

```r
as.numeric(c("0x ", "0x.", "0xp3", "0x1.8.8", "0x1..8"))   # 0 0 0 24.5 1.5; NA expected
```

## Cause

Nothing checks that a hex digit was read, and a second `.` resets the
exponent counter instead of ending the number (trunk unchanged).

## Bugzilla and R-devel

The `.` handling comes from
[PR#18805](https://bugs.r-project.org/show_bug.cgi?id=18805)'s fix (R
4.5.0), and [PR#18819](https://bugs.r-project.org/show_bug.cgi?id=18819)
made the exponent optional; neither checked for missing digits or a
second point.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#20` (2 rows, `*`).

## Evidence

- [run 51874124502](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51874124502) (Stage 5, PR #8)
