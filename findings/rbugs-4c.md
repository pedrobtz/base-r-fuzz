# rbugs-4c: Windows arm64: `sprintf("%a", DBL_MAX)` writes `0x0.fffffffffffff8p+1024`

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#4](https://github.com/pedrobtz/r-bugs/issues/4) |
| stage | 2 |
| harness | none (found while checking the patch in PR #3) |
| platforms | Windows arm64, Windows x64 |
| R versions | 4.6.2, R-devel r91158, r91161 |
| Bugzilla | no prior report; checked 2026-12-26 |

## Reproduction

```r
sprintf("%a", .Machine$double.xmax)   # "0x0.fffffffffffff8p+1024"; C wants "0x1.fffffffffffffp+1023"
```

## Cause

trio's `TrioWriteDouble()` takes the hexadecimal exponent of `%a` from
`log10(x) / log10(16)`, which can round to the wrong side of an
integer. Where `long double` is `double` (aarch64), it rounds up for the
largest double below each power of 16, which is then written with a
leading 0. The value is right, but C requires a nonzero leading digit
for a normal number.

Group 2's CI found the x86_64 side as well: with the x87 `long double`,
the logarithm rounds down for some exact powers of 16, so
`sprintf("%a", 2^-1008)` gives `"0x2p-1009"` on Windows x86_64. Of
112,225 `%a` strings (random normal doubles and the ends of each
binade), 1,022 differed from glibc's on aarch64, all with a leading 0,
and 64 on x86_64, all with a leading 2.

Later runs of the same build on Windows x86_64, 51958645448, 51967149733
and 51975130604, found one more form. The number of exponent digits was
also counted with a logarithm, and there `log10l(1000)` came out above
3, so `sprintf("%a", 2^999)` gave `"0x1p+0999"`. Of the 112,225 strings,
164 differed from glibc's: 102 with the exponent 999 or -999 in four
digits and 62 with a leading 2. Runs 51933765385 and 51943423433 gave
`"0x1p+999"` and 64 with a leading 2. The logs do not name the
processor, but the build and the inputs were the same, so the x87
logarithm differs between machines. Rosetta 2's x87 emulation writes
`"0x1p+0999"` too.

## Bugzilla and R-devel

No Bugzilla report mentions trio or `%a` output on Windows. Patch
ready: commit 2 of
[pedrobtz/r-svn#15](https://github.com/pedrobtz/r-svn/pull/15), in
group 2, which also counts the exponent's digits with integer
arithmetic. Its Bugzilla text is in pedrobtz/r-findings
`2026-12/group-2-windows-formatting.md` (private).

## Fingerprints

No harness checks the form of `%a` output, only its value. Stage 9's
platform comparison compares the form across platforms, and the probe
of `r-patch-windows.yml` compares it with glibc's. In
`findings/known.tsv`, under issue #4 (Stage 9's row names it
`pedrobtz/r-bugs#4`, the two added since `pedrobtz/r-findings#4`):

- `platforms: double_format: deparse hexNumeric: near DBL_MAX: differs
  on windows-aarch64`, the leading 0 (added by Stage 9)
- `platforms: double_format: deparse hexNumeric: ordinary
  1e-308..1e-23: differs on windows-x86_64` and `... ordinary
  1e23..1e307: differs on windows-x86_64`, the four-digit exponent
- `platforms: serialize_roundtrip: serialize v2 ascii=NA: expression:
  differs on windows-x86_64` and the same for `v3`, the four-digit
  exponent in `serialize(ascii = NA)` (added by PR #38)
- the same two for `double`, from run 53004953079: its 3.2e-301 ends in
  `p-0999`, confirmed by the hash of the text

The fuzz workflow's run 51992630877 found the two `hexNumeric` rows as
new. Its CRAN R 4.6.2 job on windows-latest wrote `-0x1.3a37dc6263d97p-0999`, where
its R-devel job, on another machine, wrote `p-999`. So released R does
it too, on some machines. The leading 2 of x86_64 is not a fingerprint:
C allows any nonzero leading digit, and `harnesses/double_format.R`
counts it as documented.

## Evidence

<!-- markdownlint-disable MD013 -->
- [run 51862617131](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51862617131) (PR #3)
- [run 51933765385](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51933765385) (PR #17: group 2's patch; 0 of 112,225 `%a` strings differ from glibc's on either architecture)
- [run 51958645448](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51958645448) (PR #17: unpatched x86_64 gives `"0x1p+0999"` for 2^999, and 164 of 112,225 `%a` strings differ; patched, 0 on either architecture)
- [run 51967149733](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51967149733) (PR #17, first attempt: the same on unpatched x86_64)
- [run 51975130604](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51975130604) (PR #17: the same on unpatched x86_64; patched, 0 on either architecture)
- [run 51992630877](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51992630877) (PR #17, the fuzz workflow: R 4.6.2 on windows-latest writes `p-0999` and `p+0999` in `deparse(control = "hexNumeric")`)
- [run 52063948061](https://github.com/pedrobtz/base-r-fuzz/actions/runs/52063948061) (PR #38: R-devel on windows-latest writes `0x1.d67f37828c774p-0999` in `serialize(ascii = NA)`)
<!-- markdownlint-enable MD013 -->
