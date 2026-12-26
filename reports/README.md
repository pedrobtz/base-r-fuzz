# Reports to R

The bugs in [findings/README.md](../findings/README.md) go to R's
Bugzilla in six groups, so there are fewer reports to file. Each group
is one pull request in
[pedrobtz/r-svn](https://github.com/pedrobtz/r-svn), branched from
trunk, with one commit per bug so R-core can take or drop each one.
Each group gets a regression test per bug, `make check-devel`, green CI
on the fork, and the text to paste here as
`reports/group-<n>-<name>.md`, with the patch next to it. Next to
them, `reports/group-<n>-bugzilla.md` gives every Bugzilla field to
fill in, in filing order, each in a block ready to copy: product,
component, version, hardware, OS, severity, summary, description, and
each attachment with its description. The maintainer files the
reports. Groups are done one at a time, in this
order.

- **1. Number parsing** rbugs-4a, rbugs-6, rbugs-7, rbugs-20, rbugs-30. Where:
  `R_strtod`, `strtoi`. On Bugzilla: on PR#19091 and PR#19353.
- **2. Windows formatting** rbugs-4b, rbugs-4c, rbugs-24. Where: trio. On
  Bugzilla: new.
- **3. Integer coercion and formatting** rbugs-19, rbugs-21, rbugs-22a to 22c,
  rbugs-23. Where: `coerce.c`, `sprintf.c`, `prettyNum`, `summary.c`. On
  Bugzilla: new.
- **4. Encoding** rbugs-8, rbugs-9, rbugs-10a, rbugs-11, rbugs-12, rbugs-13.
  Where: `iconv`, `nchar`. On Bugzilla: new, citing PR#19207 and PR#19119.
- **5. Deparse round trips** rbugs-14a to 14d, rbugs-15b to 15g, rbugs-16b to
  16f. Where: `deparse.c`. On Bugzilla: new; rbugs-15a as a patch on PR#18769.
- **6. Date-times** rbugs-26, rbugs-27a to 27c, rbugs-28. Where: `datetime.c`,
  `dates.R`, `datetime.R`. On Bugzilla: new.
- **7. Byte compiler** rbugs-31, rbugs-32, rbugs-33, rbugs-34. Where:
  `cmp.R` (compiler package), `eval.c`, `arithmetic.c`. On Bugzilla:
  new for 31 to 33; 34 as a comment on PR#19286 (same R 4.6.0 change)
  or new, decided with the patch. Found by Stage 7, after the six
  groups were planned.
- **8. ALTREP** rbugs-35, rbugs-36, rbugs-37, rbugs-38a, rbugs-38b.
  Where: `sort.c`, `sort.R`, `altclasses.c`, `format.c`. On Bugzilla:
  new. Found by Stage 8.
- **9. Rounding and accumulation** rbugs-41, rbugs-42, rbugs-43. Where:
  `nmath/fround.c`, `nmath/fprec.c`, `main/summary.c`. On Bugzilla: new,
  citing PR#17668 and PR#18889 for 41 and 42. Found by Stage 9.

Group 1's patch goes on PR#19091, with a note on PR#19353. rbugs-20
and rbugs-30 are extra commits in it.

Not reported:

- rbugs-5, rbugs-10b, rbugs-16a and rbugs-39 are fixed in R-devel.
- rbugs-40 duplicates PR#19354, closed as fixed in r90948.
- rbugs-25 duplicates PR#14845, which R-core closed as documented.
- rbugs-29 is item 2 of PR#19353, the maintainer's own report, which
  already has a patch.
- rbugs-17 and rbugs-18 (self-attributed environments) are held: R-core
  has called attributes on environments a bad idea (PR#16441).
