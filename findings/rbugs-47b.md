# rbugs-47b: huge date-times: `localtime0()` casts an out-of-range double to `time_t`

| | |
| --- | --- |
| r-findings draft | [pedrobtz/r-findings#47](https://github.com/pedrobtz/r-findings/issues/47) (part b) |
| stage | 10 |
| harness | posixct_utc |
| platforms | all with a 64-bit `time_t` (undefined behaviour; seen with UBSan on Linux x86_64) |
| R versions | R-devel r91162 |
| Bugzilla | no prior report; related to [PR#19038](https://bugs.r-project.org/show_bug.cgi?id=19038); checked 2026-12-26 |

## Reproduction

```r
as.POSIXlt(.POSIXct(1e19, "UTC"))    # NA, correctly
as.POSIXlt(.POSIXct(-1e19, "UTC"))   # NA, correctly
```

On R-devel built with UBSan:

```text
datetime.c:629:2: runtime error: 1e+19 is outside the range of representable values of type 'long int'
    #0 in localtime0 /opt/R-src/src/main/datetime.c:629
    #1 in do_asPOSIXlt /opt/R-src/src/main/datetime.c:1168
    #2 in bcEval_loop /opt/R-src/src/main/eval.c:8285
```

and, for negative times, also

```text
datetime.c:629:2: runtime error: signed integer overflow: -9223372036854775808 - 1 cannot be represented in type 'long int'
    #0 in localtime0 /opt/R-src/src/main/datetime.c:629
    #1 in do_asPOSIXlt /opt/R-src/src/main/datetime.c:1168
```

R returns NA, which is right. Both conversions are undefined behaviour
(C11 6.3.1.4p1, 6.5p5).

## Cause

`localtime0()` in `src/main/datetime.c` checks the range of `d` only
for a 32-bit `time_t`, or where mktime is known not to work. On Linux
and macOS with a 64-bit `time_t`, `OK` stays true for every finite
`d`, and line 629 expands `LOCALTIME_MK_` (line 360):

```c
time_t t_ = (time_t) d;
if (d < 0. && d != (double) t_) t_--
```

For |d| of 2^63 or more, the cast is out of range. On x86_64 it gives
`LONG_MIN`, and the decrement then overflows. The internal-tzcode path
(line 393, used on macOS and Windows) expands the same macro. A check
that `d` is within the range of `time_t` before the cast, giving NA
otherwise, avoids both.

## Bugzilla and R-devel

Searches for "localtime0", "time_t", "as.POSIXlt large", "POSIXct
huge" and "POSIXlt overflow" found PR#19038 (another function, with
years near `INT_MAX`), PR#18989 (a wishlist) and PR#18521 (ppc32). Trunk
r91162 has the same code. R-devel's NEWS has no entry.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-findings#47`, 2 rows for
`linux-x86_64`: `posixct_utc: sanitizer: UBSan: float-cast-overflow:
src/main/datetime.c:localtime0` and the same with
`signed-integer-overflow`. Corpus seeds:
`corpus/posixct_utc/r-findings-47b-1e19-s` and
`r-findings-47b-minus-1e19-s`.

## Evidence

- [CI run 51992463029](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51992463029) (the posixct_utc job, 20 inputs each) and [run 52002786396](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52002786396)
- [CI run 52007768876](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52007768876): the reproduction above, in the build job
