# rbugs-19b: `as.integer(complex(real = 2^31))` is `.Machine$integer.max` on arm64

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-findings#19](https://github.com/pedrobtz/r-findings/issues/19) |
| stage | 5 |
| harness | none (found while preparing group 3's patch) |
| platforms | macOS arm64, Linux arm64, Windows arm64 (the value); x86_64 (no warning); undefined behaviour everywhere |
| R versions | 4.6.2, R-devel r91163 |
| Bugzilla | no prior report; checked 2026-12-27 |

## Reproduction

```r
as.integer(complex(real = 2^31))   # 2147483647 on arm64; NA without a warning on x86_64
as.integer(2^31)                   # NA, "NAs introduced by coercion to integer range"
```

## Cause

`IntegerFromComplex()` in `src/main/coerce.c` tests the real part with
`x.r > INT_MAX+1.`, where `IntegerFromReal()` has `x >= INT_MAX+1.`.
So a real part of exactly 2^31 is cast to `int`, which C leaves
undefined for a value out of range: arm64 saturates to `INT_MAX`, and
x86_64 gives `INT_MIN`, which is `NA_integer_`, but without the
warning. UBSan on Linux x86_64 reports `coerce.c:145:19: runtime
error: 2.14748e+09 is outside the range of representable values of
type 'int'`.

Found while writing rbugs-19's fix, in the function next to
`IntegerFromString()`.

## Bugzilla and R-devel

No report on `IntegerFromComplex()` or on `as.integer()` of complex
numbers at 2^31. Fixed by commit 2 of
[pedrobtz/r-svn#16](https://github.com/pedrobtz/r-svn/pull/16), in
group 3; its Bugzilla text is in pedrobtz/r-findings
`2026-12/group-3-integer.md` (private).

## Fingerprints

None: no harness converts complex numbers to integer.

## Evidence

<!-- markdownlint-disable MD013 -->
- [run 52034607728](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52034607728) (PR #34: group 3's patch; its test block fails on every unpatched build, under UBSan too, and passes on every patched one)
<!-- markdownlint-enable MD013 -->
