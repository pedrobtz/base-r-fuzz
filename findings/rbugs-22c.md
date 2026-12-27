# rbugs-22c: With `big.mark`, `formatC()` drops the blank of the `" "` flag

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
formatC(1234567L, flag = " ", big.mark = ",")   # "1,234,567"; " 1,234,567" expected
```

## Cause

The same `preserve.width = "individual"` code strips the leading blank.

## Bugzilla and R-devel

No report.

Patch ready: commit 6 of
[pedrobtz/r-svn#16](https://github.com/pedrobtz/r-svn/pull/16), in
group 3; its Bugzilla text is in pedrobtz/r-findings
`2026-12/group-3-integer.md` (private).

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#22` rows with note
"prettyNum() ..." and the space flag.

## Evidence

- [run 51874124502](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51874124502) (Stage 5, PR #8)
<!-- markdownlint-disable-next-line MD013 -->
- [run 52034607728](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52034607728) (PR #34: group 3's patch; none of rbugs-22c's fingerprints on the patched builds)
