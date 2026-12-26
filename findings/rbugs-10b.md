# rbugs-10b: `iconv(sub = "Unicode"/"c99")` never returns on bytes `utf8toucs()` cannot decode

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#10](https://github.com/pedrobtz/r-bugs/issues/10) |
| stage | 4 |
| harness | utf8_iconv |
| platforms | all |
| R versions | 4.6.2 only |
| Bugzilla | fixed in R-devel [r90659](https://github.com/r-devel/r-svn/commit/cf22bdfad2161aa9b2f8e79b786b68588936d722) ([PR#19207](https://bugs.r-project.org/show_bug.cgi?id=19207), CLOSED FIXED); checked 2026-12-26 |

## Reproduction

```r
iconv("\xff", "UTF-8", "UTF-8", sub = "Unicode")                 # never returns in R 4.6.2
iconv(intToUtf8(0xFFFF), "UTF-8", "latin1", sub = "Unicode")      # never returns in R 4.6.2
```

## Cause

When `utf8toucs()` fails, the Unicode/c99 branch writes and consumes
nothing, and `Riconv()` stops at the same byte again.

## Bugzilla and R-devel

[PR#19207](https://bugs.r-project.org/show_bug.cgi?id=19207) (Kevin
Ushey) is the same function and behaviour. Fixed in trunk by r90659; not
in R-4-6-branch and not in NEWS. The harness probes for the hang once
per R build and fingerprints the skipped inputs.

## Fingerprints

In `findings/known.tsv`: `R PR#19207` (1 row, `*`: `iconv
sub=Unicode/c99: not run: never returns in this R (PR#19207)`).

## Evidence

- [run 51866125701](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51866125701) (Stage 4, PR #6)
- [Stage 4 write-up](https://github.com/pedrobtz/base-r-fuzz/pull/6#issuecomment-8079535342)
