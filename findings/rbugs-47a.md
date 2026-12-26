# rbugs-47a: huge Dates: `do_D2POSIXlt()` casts an out-of-range remainder to `int`

| | |
| --- | --- |
| r-findings draft | [pedrobtz/r-findings#47](https://github.com/pedrobtz/r-findings/issues/47) (part a) |
| stage | 10 |
| harness | date_civil |
| platforms | all (undefined behaviour; seen with UBSan on Linux x86_64) |
| R versions | R-devel r91162 |
| Bugzilla | no prior report; related to [PR#19038](https://bugs.r-project.org/show_bug.cgi?id=19038); checked 2026-12-26 |

## Reproduction

```r
as.POSIXlt(.Date(1e27))   # NA, correctly
format(.Date(1e27))       # NA, through the same code
```

On R-devel built with UBSan (`.github/workflows/sanitised.yml`):

```text
datetime.c:1677:34: runtime error: 1.37439e+11 is outside the range of representable values of type 'int'
    #0 in do_D2POSIXlt /opt/R-src/src/main/datetime.c:1677
    #1 in bcEval_loop /opt/R-src/src/main/eval.c:8285
    #2 in bcEval /opt/R-src/src/main/eval.c:7667
    #3 in Rf_eval /opt/R-src/src/main/eval.c:1167
    ...
    #7 in do_usemethod /opt/R-src/src/main/objects.c:602
```

The value R returns is right: the year is outside `int` anyway, and
the code later sets the result to NA. The cast itself is undefined
behaviour (C11 6.3.1.4p1), and what the compiler makes of it is not
specified.

## Cause

`do_D2POSIXlt()` in `src/main/datetime.c` (line 1677 in trunk r91162)
reduces the day count modulo 400 years:

```c
double rounds = floor(floor(x_i) / 146097.0);
int day = (int) (floor(x_i) - 146097.0 * rounds);
```

The remainder is in [0, 146097) only while `146097.0 * rounds` is
exact. From about 1e27 days, the product is rounded, and the difference
can be any multiple of the spacing of doubles there. `1e27` gives
1.37e11, and the cast to `int` is out of range. A range check on the
remainder, or the remainder computed with `fmod()`, avoids the cast.

## Bugzilla and R-devel

Searches for "D2POSIXlt", "Date2POSIXlt", "as.POSIXlt Date large",
"huge Date", "Date overflow", "datetime.c" and "146097" found only
PR#19038 (`as.POSIXct()` of a POSIXlt whose year is near
`.Machine$integer.max`), which is about another function. Trunk r91162
has the same code. R-devel's NEWS has no entry.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-findings#47`, 1 row for
`linux-x86_64`: `date_civil: sanitizer: UBSan: float-cast-overflow:
src/main/datetime.c:do_D2POSIXlt`. Corpus seed:
`corpus/date_civil/r-findings-47a-1e27-days`.

## Evidence

- [CI run 51992463029](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51992463029) (the date_civil job, 20 inputs) and [run 52002786396](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52002786396)
- [CI run 52007768876](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52007768876): the reproduction above, in the build job
