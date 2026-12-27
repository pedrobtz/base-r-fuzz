# rbugs-23: `sum()` of several integer arguments returns double when a partial sum overflows

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#23](https://github.com/pedrobtz/r-bugs/issues/23) |
| stage | 5 |
| harness | integer_arith |
| platforms | all |
| R versions | 4.6.2, R-devel |
| Bugzilla | no prior report; related to [PR#17372](https://bugs.r-project.org/show_bug.cgi?id=17372); checked 2026-12-26 |

## Reproduction

```r
typeof(sum(.Machine$integer.max, 1L, -1L))     # "double"
typeof(sum(c(.Machine$integer.max, 1L, -1L)))  # "integer"
```

## Cause

`do_summary()` switches `ans_type` to REALSXP after each argument, from
the running total.

## Bugzilla and R-devel

[PR#17372](https://bugs.r-project.org/show_bug.cgi?id=17372) (fixed in
r74107, 2018) made the result type independent of argument order for
complex and character arguments. This case, integer arguments only, is
different.

Patch ready: commit 7 of
[pedrobtz/r-svn#16](https://github.com/pedrobtz/r-svn/pull/16), in
group 3; its Bugzilla text is in pedrobtz/r-findings
`2026-12/group-3-integer.md` (private).

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#23` (3 rows, `*`).

## Evidence

- [run 51874124502](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51874124502) (Stage 5, PR #8)
<!-- markdownlint-disable-next-line MD013 -->
- [run 52034607728](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52034607728) (PR #34: group 3's patch; none of rbugs-23's fingerprints on the patched builds)
