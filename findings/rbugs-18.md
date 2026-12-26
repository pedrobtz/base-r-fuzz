# rbugs-18: Assigning a self-attributed environment into a list overflows the C stack and kills R

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#18](https://github.com/pedrobtz/r-bugs/issues/18) |
| stage | 3 |
| harness | serialize_roundtrip, deparse_roundtrip (the generator) |
| platforms | all |
| R versions | 4.6.2, R-devel |
| Bugzilla | no prior report; related to [PR#16441](https://bugs.r-project.org/show_bug.cgi?id=16441); checked 2026-12-26 |

## Reproduction

```r
e <- new.env(); attr(e, "a") <- e
l <- list(1)
tryCatch(l[[1]] <- e, error = function(c) conditionMessage(c))   # segfault: C stack overflow
```

## Cause

Probably the same unbounded walk over environment attributes as
rbugs-17.

## Bugzilla and R-devel

[PR#16441](https://bugs.r-project.org/show_bug.cgi?id=16441) added
`R_CheckStack()` calls for `object.size()`; this path has none.

## Fingerprints

In `findings/known.tsv`: none: the generator now avoids these
environments.

## Evidence

- [run 51873973033](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51873973033) (Stage 3, PR #7)
