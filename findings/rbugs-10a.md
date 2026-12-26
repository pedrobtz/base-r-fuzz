# rbugs-10a: `iconv(sub = "Unicode"/"c99")` treats U+FFFE and U+FFFF as invalid bytes

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#10](https://github.com/pedrobtz/r-bugs/issues/10) |
| stage | 4 |
| harness | utf8_iconv |
| platforms | all |
| R versions | R-devel |
| Bugzilla | no prior report; related to [PR#19207](https://bugs.r-project.org/show_bug.cgi?id=19207); checked 2026-12-26 |

## Reproduction

```r
iconv(intToUtf8(0xFFFE), "UTF-8", "latin1", sub = "Unicode")   # "<ef><bf><be>"; "<U+FFFE>" expected
iconv(intToUtf8(0xFFFF), "UTF-8", "latin1", sub = "c99")       # "<ef><bf><bf>"; "\\uffff" expected
```

## Cause

`utf8toucs()` in `src/main/util.c` returns -1 for 0xFFFE and 0xFFFF
(still so in trunk). They are valid scalar values, and `?intToUtf8`
calls noncharacters valid.

## Bugzilla and R-devel

Not reported.
[PR#19207](https://bugs.r-project.org/show_bug.cgi?id=19207)'s fix
(r90659) is what makes R-devel substitute `<xx>` here instead of
hanging; the rejection of the noncharacters predates it.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#10` (12 rows, `*`, R-devel
only).

## Evidence

- [run 51866125701](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51866125701) (Stage 4, PR #6)
- [run 51865058428](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51865058428) (reproductions on all eight jobs)
- [Stage 4 write-up](https://github.com/pedrobtz/base-r-fuzz/pull/6#issuecomment-8079535342)
