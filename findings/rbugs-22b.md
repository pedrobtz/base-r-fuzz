# rbugs-22b: With `big.mark`, `format()` and `formatC()` exceed the requested width

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#22](https://github.com/pedrobtz/r-bugs/issues/22) |
| stage | 5 |
| harness | integer_format |
| platforms | all |
| R versions | 4.6.2, R-devel |
| Bugzilla | no prior report; related to [PR#9114](https://bugs.r-project.org/show_bug.cgi?id=9114); checked 2026-12-26 |

## Reproduction

```r
nchar(format(1234567L, width = 12, big.mark = ","))               # 14, not 12
nchar(formatC(1234567L, width = 12, flag = "-", big.mark = ","))  # 14
```

## Cause

`prettyNum()`'s `preserve.width` code: "common" never removes the
original padding, and "individual" removes only leading blanks.

## Bugzilla and R-devel

[PR#9114](https://bugs.r-project.org/show_bug.cgi?id=9114) (fixed 2006)
was `trim = TRUE` with `big.mark`; nothing on width.

Patch ready: commit 5 of
[pedrobtz/r-svn#16](https://github.com/pedrobtz/r-svn/pull/16), in
group 3; its Bugzilla text is in pedrobtz/r-findings
`2026-12/group-3-integer.md` (private).

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#22` rows with note
"prettyNum() inserts big.mark after padding ..." (23 rows, shared with
rbugs-22c).

## Evidence

- [run 51874124502](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51874124502) (Stage 5, PR #8)
<!-- markdownlint-disable-next-line MD013 -->
- [run 52034607728](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52034607728) (PR #34: group 3's patch; none of rbugs-22b's fingerprints on the patched builds)
