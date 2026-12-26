# rbugs-40: A wrapper of a wrapper is unusable after `serialize()`: "REFCNT on locked WRAPPER data"

| | |
| --- | --- |
| r-findings draft | [pedrobtz/r-findings#40](https://github.com/pedrobtz/r-findings/issues/40) |
| stage | 8 |
| harness | altrep_compare |
| platforms | all |
| R versions | 4.6.2 only |
| Bugzilla | duplicate of [PR#19354](https://bugs.r-project.org/show_bug.cgi?id=19354) item 1 (CLOSED FIXED; the maintainer's own report), fixed in R-devel [r90948](https://github.com/r-devel/r-svn/commit/654a9ec742a7e1b2293c4fe8dbbf441a16dde6bd); checked 2026-12-26 |

## Reproduction

```r
y <- sort(sort(c(3, 1, 2)), decreasing = TRUE, method = "shell")
invisible(serialize(y, NULL, version = 2))   # locks y's data
invisible(serialize(y, NULL, version = 3))
sum(y)
## Error: REFCNT on locked WRAPPER data increased to 2
```

`sort()` of a sorted wrapper with another method wraps the wrapper.
A version 2 `serialize()` asks for a writable data pointer, which locks
the outer wrapper's data; version 3 then serializes the inner wrapper
by its state.

## Cause

`wrapper_Serialized_state()` returns `CONS(wrapped, meta)`, which
raises the wrapped object's reference count for good, and
`WRAPPER_WRAPPED_RW()` signals an error when locked data is shared.

## Bugzilla and R-devel

PR#19354 item 1 reports it with `.Internal(wrap_meta())`; this is the
same bug reached from base R. Trunk r90948 uses `CONS_NR()`.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-findings#40` (`*`), 48 rows: the
`altrep_compare` fingerprints `serialize: value: unreadable` and
`serialize: original: unreadable` of an integer or double wrapper of a
wrapper, with any edge.
The rows list every class the bug can show under, not only those the
runs saw, so that one bug does not keep giving new fingerprints.
The R-devel jobs do not see them. The rows are `*` because
`scripts/run.R` matches rows by platform, not by R version; an R-devel
job lists them as unseen, which does not fail it.

## Evidence

- Local runs on macOS arm64, R 4.6.2 (Stage 8, PR #21)
- [CI run 51937244321](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51937244321) (PR #21): the four R 4.6.2 jobs and none of the R-devel jobs
