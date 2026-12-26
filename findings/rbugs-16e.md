# rbugs-16e: `deparse()` puts parentheses around a compound assignment target

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#16](https://github.com/pedrobtz/r-bugs/issues/16) |
| stage | 3 |
| harness | deparse_roundtrip |
| platforms | all |
| R versions | 4.6.2, R-devel |
| Bugzilla | no prior report; checked 2026-12-26 |

## Reproduction

```r
deparse(quote(`<<-`(while (c) "NA", f)))   # "(while (c) \"NA\") <<- f": reads back with a `(` call
```

## Cause

The target is parenthesised to keep precedence, and the parentheses
become part of the call.

## Bugzilla and R-devel

No report.

## Fingerprints

In `findings/known.tsv`: `pedrobtz/r-bugs#16` rows with classes `` call
`<<-` ``, `` call `while` `` and other special forms.

## Evidence

- [run 51873973033](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51873973033) (Stage 3, PR #7)
