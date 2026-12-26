# rbugs-17: `identical()` errors with protect stack overflow on two self-attributed environments

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#17](https://github.com/pedrobtz/r-bugs/issues/17) |
| stage | 3 |
| harness | serialize_roundtrip, deparse_roundtrip (the comparator) |
| platforms | all |
| R versions | 4.6.2, R-devel |
| Bugzilla | no prior report; related to [PR#16441](https://bugs.r-project.org/show_bug.cgi?id=16441); checked 2026-12-26 |

## Reproduction

```r
e <- new.env(); attr(e, "a") <- e
f <- new.env(); attr(f, "a") <- f
identical(e, f)   # Error: protect(): protection stack overflow
```

## Cause

`R_compute_identical()` recurses into the attributes of environments
without a visited set. `?identical` says it never gives an error.

## Bugzilla and R-devel

[PR#16441](https://bugs.r-project.org/show_bug.cgi?id=16441) (2015) is
the same input crashing `object.size()`, `print()` and `str()`; Luke
Tierney fixed those and wrote that "attributes on environments are
always a bad idea". `identical()` was not covered.

## Fingerprints

In `findings/known.tsv`: none: the generator now avoids these
environments.

## Evidence

- [run 51873973033](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51873973033) (Stage 3, PR #7)
