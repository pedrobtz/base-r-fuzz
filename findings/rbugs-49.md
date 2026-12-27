# rbugs-49: `[[` with a huge real index: `Rf_get1index()` casts it to `R_xlen_t`

| | |
| --- | --- |
| r-findings draft | [pedrobtz/r-findings#49](https://github.com/pedrobtz/r-findings/issues/49) |
| stage | 10 |
| harness | compiler_eval |
| platforms | all (undefined behaviour; seen with UBSan on Linux x86_64) |
| R versions | R-devel r91162 |
| Bugzilla | duplicate of [PR#19051](https://bugs.r-project.org/show_bug.cgi?id=19051) (NEW, open; its patch, attachment 3674, changes this line); checked 2026-12-26 |

## Reproduction

```r
list(1)[[1e308]]   # Error: subscript out of bounds, correctly
```

On R-devel built with UBSan:

```text
subscript.c:272:49: runtime error: 1e+308 is outside the range of representable values of type 'long int'
    #0 in Rf_get1index /opt/R-src/src/main/subscript.c:272
    #1 in do_subset2_dflt /opt/R-src/src/main/subset.c:1106
    #2 in do_subset2 /opt/R-src/src/main/subset.c:952
```

## Cause

`get1index()` in `src/main/subscript.c` (line 272 in trunk r91162)
converts any finite real index of 1 or more with
`indx = (R_xlen_t)(dblind - 1)`, which is out of range from 2^63.

## Bugzilla and R-devel

PR#19051, "casts from double to R_xlen_t can trigger undefined
behaviour" (2026-04-14, NEW), reports the same family from `1[1e101]`
with ASan and UBSan. Its patch replaces this cast with
`R_truncate_double_xlen()`. It is not applied in trunk r91162, and
R-devel's NEWS has no entry.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-findings#49`, 2 rows for
`linux-x86_64`:

- `compiler_eval: sanitizer: UBSan: float-cast-overflow:
  src/main/subscript.c:Rf_get1index`
- `compiler_eval: sanitizer: UBSan: float-cast-overflow:
  src/main/subset.c:scalarIndex`, found in Stage 11's sanitised run:
  `scalarIndex()` (`src/main/subset.c`, line 716, reached from
  `do_subset_dflt()`) casts a real `[` index of 1e308 to `R_xlen_t`.
  PR#19051's report lists `subset.c:716` among its sites, so it is
  the same bug.

Corpus seeds: `corpus/compiler_eval/r-findings-49-huge-index` and
`corpus/compiler_eval/r-findings-49-scalar-index`, the generated
programs that found them.

## Evidence

- [CI run 51992463029](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51992463029) (the compiler_eval job) and [run 52002786396](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52002786396)
- [CI run 52007768876](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52007768876): the reproduction above, in the build job
- [CI run 52026721953](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52026721953) (Stage 11's sanitised run, R-devel r91163): the `scalarIndex` report
