# rbugs-19: arm64: `as.integer("NaN")` is 0 instead of NA

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#19](https://github.com/pedrobtz/r-bugs/issues/19) |
| stage | 5 |
| harness | integer_parse, altrep_compare, compiler_eval |
| platforms | macOS arm64, Linux arm64, Windows arm64 (undefined behaviour everywhere: UBSan reports it on Linux x86_64) |
| R versions | 4.6.2, R-devel |
| Bugzilla | no prior report; checked 2026-12-26 |

## Reproduction

```r
as.integer(c("NaN", "-nan"))     # 0 0 on arm64; NA elsewhere
as.integer(NaN)                  # NA (correct)
```

## Cause

`IntegerFromString()` in `src/main/coerce.c` casts with `(int) xdouble`
and has no `ISNAN()` check (still so in trunk). The cast is undefined in
C: arm64 gives 0, x86_64 gives INT_MIN, which is NA_integer_ by luck.

Stage 10's sanitized R-devel confirms it on x86_64, where the result is
right but the cast is still undefined:

```text
coerce.c:172:3: runtime error: nan is outside the range of representable values of type 'int'
    #0 in Rf_IntegerFromString /opt/R-src/src/main/coerce.c:172
    #1 in coerceToInteger /opt/R-src/src/main/coerce.c:542
    #2 in Rf_coerceVector /opt/R-src/src/main/coerce.c:1287
```

## Bugzilla and R-devel

No report on `IntegerFromString()` or `as.integer("NaN")`.

Patch ready: commit 1 of
[pedrobtz/r-svn#16](https://github.com/pedrobtz/r-svn/pull/16), in
group 3; its Bugzilla text is in pedrobtz/r-findings
`2026-12/group-3-integer.md` (private).

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#19` (6 rows: macos-aarch64,
linux-aarch64 (first seen in PR #34's unpatched Linux arm64 build) and
windows-aarch64, and from Stage 10 `integer_parse: sanitizer: UBSan:
float-cast-overflow: src/main/coerce.c:Rf_IntegerFromString` for
linux-x86_64, from the corpus seed `r-bugs-19-nan`, and the same report
under `altrep_compare` and `compiler_eval`, whose programs reach
`as.integer("NaN")` too. Those two have no corpus seed: the result differs
between arm64 and x86_64, which the compare job would report as new).

## Evidence

- [run 51874124502](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51874124502) (Stage 5, PR #8)
- [run 51992463029](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51992463029) (Stage 10, the sanitized integer_parse job) and [run 52007768876](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52007768876) (the report above, in the build job)
<!-- markdownlint-disable-next-line MD013 -->
- [run 52034607728](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52034607728) (PR #34: group 3's patch; none of rbugs-19's fingerprints on the patched builds)
- [run 52973120199](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52973120199) (31 December, sanitised): the `altrep_compare` report
