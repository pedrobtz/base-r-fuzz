# rbugs-66: `qt()` is about 1e-9 off in the far lower log tail for large df

Recorded during the pause, not investigated.

| | |
| --- | --- |
| r-findings draft | [pedrobtz/r-findings#66](https://github.com/pedrobtz/r-findings/issues/66) |
| stage | 12 (pause) |
| harness | distributions |
| platforms | all |
| R versions | 4.6.2, R-devel |
| Bugzilla | not checked |

## Reproduction

```r
x <- -2193.8167695999146; df <- 1665422.697265625
lp <- pt(x, df, log.p = TRUE)   # -1131139.8603299109, MPFR's to the last bit
qt(lp, df, log.p = TRUE)        # -2193.8167688365929: 3.5e-10 relative error
```

## Cause

Not investigated. It is not rbugs-58, which is `qt()` for df < 1.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-findings#66`, 1 row, platform `*`:

- `distributions: qt: more than the tolerance from the quantile:
  parameter above 1e5`

Corpus seed: `corpus/distributions/r-findings-66-qt-tol-q-par-above-1e5`.

## Evidence

<!-- markdownlint-disable MD013 -->
- [run 52069997800](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52069997800) (PR #38, the fixed batch: all eight jobs)
- Arb gives the same log tail for `pt()`, and at R's `qt()` a log tail 3.8e-10
  off, relatively (2026-12-31, `scripts/audit/`)
<!-- markdownlint-enable MD013 -->
