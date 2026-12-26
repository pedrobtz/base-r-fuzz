# rbugs-11: `iconv(sub = "Unicode"/"c99")` names ill-formed bytes past U+10FFFF as code points

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#11](https://github.com/pedrobtz/r-bugs/issues/11) |
| stage | 4 |
| harness | utf8_iconv |
| platforms | all (output differs on Windows) |
| R versions | R-devel |
| Bugzilla | no prior report; related to [PR#19206](https://bugs.r-project.org/show_bug.cgi?id=19206) and [PR#19207](https://bugs.r-project.org/show_bug.cgi?id=19207); checked 2026-12-26 |

## Reproduction

```r
x <- rawToChar(as.raw(c(0xf4, 0x90, 0x80, 0x80)))
iconv(x, "UTF-8", "latin1", sub = "Unicode")   # "<U+110000>" (Linux, macOS), "<U+DC00>" (Windows)
iconv(rawToChar(as.raw(c(0xfa, 0xb4, 0xbf, 0xbf, 0x9f))), "UTF-8", "latin1", sub = "Unicode")
# "<U+2D3FFDF>" (Linux, macOS)
```

## Cause

`utf8toucs()` decodes 4-byte forms past U+10FFFF and the 5- and 6-byte
forms. With 16-bit `wchar_t` (Windows) it returns a computed "high
surrogate" that is really a low one.

## Bugzilla and R-devel

[PR#19206](https://bugs.r-project.org/show_bug.cgi?id=19206) (r90658)
made `utf8toucs()` validate the continuation bytes of 5- and 6-byte
forms, and [PR#19337](https://bugs.r-project.org/show_bug.cgi?id=19337)
rejects overlong surrogates, but both still decode the forms.
[PR#19207](https://bugs.r-project.org/show_bug.cgi?id=19207)'s fix
substitutes `<xx>` where decoding fails. Nobody has reported the naming
of these bytes as code points.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#11` (6 rows: `*`,
windows-aarch64, windows-x86_64).

## Evidence

- [run 51866125701](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51866125701) (Stage 4, PR #6)
- [run 51865058428](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51865058428) (reproductions on all eight jobs)
- [Stage 4 write-up](https://github.com/pedrobtz/base-r-fuzz/pull/6#issuecomment-8079535342)
