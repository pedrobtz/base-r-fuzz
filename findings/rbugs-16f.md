# rbugs-16f: Malformed special forms deparse as valid ones: `` `if`(1) `` becomes `if (1) NULL`

| | |
| --- | --- |
| r-bugs draft | [pedrobtz/r-bugs#16](https://github.com/pedrobtz/r-bugs/issues/16) |
| stage | 3 |
| harness | none (seen while triaging Stage 3) |
| platforms | all |
| R versions | 4.6.2 |
| Bugzilla | no prior report; checked 2026-12-26 |

## Reproduction

```r
deparse(quote(`if`(1)))   # "if (1) NULL": reads back with a third element
```

## Cause

The deparser fills in the missing branch.

## Bugzilla and R-devel

No report. Related in kind to
[PR#18284](https://bugs.r-project.org/show_bug.cgi?id=18284) (fixed
2022, `` `!`(2) `` deparsed wrongly).

## Fingerprints

In `findings/known.tsv`: none: the generator does not build malformed
special forms.

## Evidence

- [run 51873973033](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51873973033) (Stage 3, PR #7)
