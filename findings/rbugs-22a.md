# rbugs-22a: `formatC()` right-justifies NA unless `flag` is exactly `"-"`

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#22](https://github.com/pedrobtz/r-bugs/issues/22) |
| stage | 5 |
| harness | integer_format |
| platforms | all |
| R versions | 4.6.2, R-devel |
| Bugzilla | no prior report; checked 2026-12-26 |

## Reproduction

```r
formatC(c(1L, NA), width = 5, flag = "-+")   # "+1   " "   NA"
```

## Cause

`formatC()` (`src/library/base/R/format.R`) tests `flag == "-"` instead
of looking for `-` among the flags (trunk unchanged).

## Bugzilla and R-devel

No report.

Patch ready: commit 4 of
[pedrobtz/r-svn#16](https://github.com/pedrobtz/r-svn/pull/16), in
group 3; its Bugzilla text is in pedrobtz/r-findings
`2026-12/group-3-integer.md` (private).

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#22` rows with note "formatC()
left-justifies NA ..." (2 rows).

## Evidence

- [run 51874124502](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51874124502) (Stage 5, PR #8)
<!-- markdownlint-disable-next-line MD013 -->
- [run 52034607728](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52034607728) (PR #34: group 3's patch; none of rbugs-22a's fingerprints on the patched builds)
