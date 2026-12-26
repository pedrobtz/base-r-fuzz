# rbugs-4d: Windows: `sprintf("%.<n>a")` is not correctly rounded (trio)

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-findings#4](https://github.com/pedrobtz/r-findings/issues/4) |
| stage | 2 |
| harness | none (found while preparing group 2's patch) |
| platforms | Windows arm64, Windows x64 |
| R versions | R-devel r91161 |
| Bugzilla | no prior report; checked 2026-12-26 |

## Reproduction

```r
sprintf("%.1a", 0x1.28p0)                 # "0x1.3p+0"; C: "0x1.2p+0" (tie, to even)
sprintf("%.5a", 0x1.fffffffffffffp+234)   # arm64: "0x2.00001p+234"; C: "0x2.00000p+234"
```

## Cause

C99 requires `%a` with a precision to be correctly rounded. trio's
`TrioWriteDouble()` rounds by adding half a unit in `long double`, so
ties go away from zero on both architectures. Where `long double` is
`double` (aarch64), a rounding that carries into the leading digit also
adds a unit to the last digit.

Measured with trio built on its own, on 3,996,836 normal doubles (a
quarter of them next to a power of 2) at precisions 0 to 13, against
the exact result (ties to even, a carry written as a leading 2, as
glibc does):

| trio | ties wrong | other wrong |
| --- | --- | --- |
| trunk, arm64 | 7,632 | 238,711 |
| trunk, x86_64 (Rosetta 2) | 7,639 | 6,900 |
| group 2's patch, arm64 | 7,632 | 185,149 |
| group 2's patch, x86_64 | 7,632 | 0 |

The rest of trunk's "other" column is rbugs-4c, which group 2 fixes.
R itself never uses `%a` with a precision, so this reaches only
users' own `sprintf()` calls. The UCRT, asked for standard rounding,
gets both examples right (`0x1.2p+0`, `0x2.00000p+234`), so group 2's
first commit could send these conversions to it as well.

## Bugzilla and R-devel

No report on trio's `%a`. Not fixed by
group 2, whose report (pedrobtz/r-findings
`2026-12/group-2-windows-formatting.md`, private) mentions it in a
"Not fixed" paragraph.

## Fingerprints

In `findings/known.tsv`: none: `double_format` checks `%a` only without
a precision, and only its value.

## Evidence

- `src/extra/trio/trio.c` compiled on its own on macOS 27.2.1, for arm64
  and for x86_64 under Rosetta 2, which reproduce Windows' two kinds of
  `long double`. The program compared `trio_snprintf()` with the
  mantissa rounded in integer arithmetic.
- The probe of
  [run 51933765385](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51933765385)
  prints both examples on Windows (its `[info]` lines).
