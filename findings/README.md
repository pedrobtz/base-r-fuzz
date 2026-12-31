# Findings

Every bug base-r-fuzz has found, one row per distinct bug. Each id
links to a note with the minimal reproduction, the cause where known,
the Bugzilla check and the evidence. `known.tsv` is what the runner
reads; the last column says which of its rows belong to the bug.

An id is `rbugs-<n>` for the pedrobtz/r-bugs draft it belongs to, with
a letter when one draft holds several bugs. Ids are stable: a bug keeps
its id when it is filed or fixed, and the row is updated.

The Bugzilla column is the result of Stage 0's check of R's Bugzilla
and R-devel's NEWS and svn log, on 2026-12-26. None of the drafts is
filed yet. A duplicate has the same function and the same behaviour;
related means an earlier report on the same code or input that does
not cover this behaviour.

There are 84 bugs. 9 duplicate an open or closed report (one of
them, rbugs-59, in part), 5 are already fixed in R-devel (one of them,
rbugs-40, duplicates a closed report too), 27 are related to an
earlier report, and 42 have no prior report. Stage 7's four (rbugs-31
to rbugs-34), Stage 8's seven (rbugs-35 to rbugs-40), Stage 9's three
(rbugs-41 to rbugs-43) and Stage 10's five (rbugs-47a to rbugs-50) were
checked on 2026-12-26 as well, and Stage 11's thirteen (rbugs-52 to
rbugs-64) and rbugs-19b, found while preparing group 3, on 2026-12-27.
Stage 10's are undefined behaviour that R's results do not show: UBSan
reports them on a sanitized R-devel. Stage 11's are wrong values
against MPFR, past tolerances that each harness's header justifies.
rbugs-66 was recorded during the pause and is not investigated or
checked against Bugzilla. rbugs-67 to rbugs-70, found on 2026-12-31, are
not in these counts.

## Catalogue

| id | stage | harness | platforms | R versions | summary | r-bugs | Bugzilla | known.tsv |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [rbugs-4a](rbugs-4a.md) | 2 | decimal_parse, double_roundtrip, deparse_roundtrip, integer_parse | macOS arm64, Windows arm64 | 4.6.2, R-devel | `R_strtod` is not correctly rounded where long double is double; DBL_MAX parses to Inf | [#4](https://github.com/pedrobtz/r-bugs/issues/4) | duplicate of [PR#19091](https://bugs.r-project.org/show_bug.cgi?id=19091) (CONFIRMED, open); patch ready: [pedrobtz/r-svn#14](https://github.com/pedrobtz/r-svn/pull/14) | `pedrobtz/r-bugs#4` rows whose note starts "R_strtod accumulates" |
| [rbugs-4b](rbugs-4b.md) | 2 | double_format, double_roundtrip, deparse_roundtrip | Windows arm64, Windows x64 | 4.6.2, R-devel | Windows: `sprintf()`/`format()` digits are wrong beyond about 15 significant digits (trio) | [#4](https://github.com/pedrobtz/r-bugs/issues/4) | no prior report; patch ready: [pedrobtz/r-svn#15](https://github.com/pedrobtz/r-svn/pull/15) | `pedrobtz/r-bugs#4` rows whose note starts "trio" |
| [rbugs-4c](rbugs-4c.md) | 2 | none (found while checking the patch in PR #3) | Windows arm64, Windows x64 | 4.6.2, R-devel r91158, r91161 | Windows arm64: `sprintf("%a", DBL_MAX)` writes `0x0.fffffffffffff8p+1024` | [#4](https://github.com/pedrobtz/r-bugs/issues/4) | no prior report; patch ready: [pedrobtz/r-svn#15](https://github.com/pedrobtz/r-svn/pull/15) | #4's rows with `deparse hexNumeric` (the platform comparison) |
| [rbugs-4d](rbugs-4d.md) | 2 | none (found while preparing group 2) | Windows arm64, Windows x64 | R-devel r91161 | Windows: `sprintf("%.<n>a")` is not correctly rounded (trio) | [#4](https://github.com/pedrobtz/r-findings/issues/4) | no prior report; not in group 2's patch | none: no harness formats `%a` with a precision |
| [rbugs-5](rbugs-5.md) | 2 | decimal_parse, double_format, deparse_roundtrip | all | 4.6.2 only | Hex constants with a binary exponent of -1024 or less parse to 0 | [#5](https://github.com/pedrobtz/r-bugs/issues/5) | fixed in R-devel [r90993](https://github.com/r-devel/r-svn/commit/da97fedef7f2e3e99da26c4d6fd67595afde0cfb) ([PR#19342](https://bugs.r-project.org/show_bug.cgi?id=19342), CLOSED FIXED) | `pedrobtz/r-bugs#5` |
| [rbugs-6](rbugs-6.md) | 2 | decimal_parse | all | 4.6.2, R-devel | Decimal strings with very many digits give NaN for representable values | [#6](https://github.com/pedrobtz/r-bugs/issues/6) | duplicate of [PR#19353](https://bugs.r-project.org/show_bug.cgi?id=19353) item 1 (UNCONFIRMED, open; the maintainer's own report); patch ready: [pedrobtz/r-svn#14](https://github.com/pedrobtz/r-svn/pull/14) | `pedrobtz/r-bugs#6` |
| [rbugs-7](rbugs-7.md) | 2 | decimal_parse | Linux x86_64, Windows x64 | 4.6.2, R-devel | x86_64: `R_strtod` is 1 ulp off on halfway, long and some short inputs | [#7](https://github.com/pedrobtz/r-bugs/issues/7) | duplicate of [PR#19091](https://bugs.r-project.org/show_bug.cgi?id=19091) comment 8 (open); patch ready: [pedrobtz/r-svn#14](https://github.com/pedrobtz/r-svn/pull/14) | `pedrobtz/r-bugs#7` |
| [rbugs-8](rbugs-8.md) | 4 | utf8_iconv | all | 4.6.2, R-devel | `iconv(toRaw = TRUE)` returns a failed raw element unchanged instead of NULL | [#8](https://github.com/pedrobtz/r-bugs/issues/8) | no prior report | `pedrobtz/r-bugs#8` |
| [rbugs-9](rbugs-9.md) | 4 | utf8_iconv | all | 4.6.2, R-devel | `iconv(sub =)` writes the substitute into UTF-16/32 output as raw ASCII bytes | [#9](https://github.com/pedrobtz/r-bugs/issues/9) | no prior report | `pedrobtz/r-bugs#9` |
| [rbugs-10a](rbugs-10a.md) | 4 | utf8_iconv | all | R-devel | `iconv(sub = "Unicode"/"c99")` treats U+FFFE and U+FFFF as invalid bytes | [#10](https://github.com/pedrobtz/r-bugs/issues/10) | no prior report; related to [PR#19207](https://bugs.r-project.org/show_bug.cgi?id=19207) | `pedrobtz/r-bugs#10` |
| [rbugs-10b](rbugs-10b.md) | 4 | utf8_iconv | all | 4.6.2 only | `iconv(sub = "Unicode"/"c99")` never returns on bytes `utf8toucs()` cannot decode | [#10](https://github.com/pedrobtz/r-bugs/issues/10) | fixed in R-devel [r90659](https://github.com/r-devel/r-svn/commit/cf22bdfad2161aa9b2f8e79b786b68588936d722) ([PR#19207](https://bugs.r-project.org/show_bug.cgi?id=19207), CLOSED FIXED) | `R PR#19207` |
| [rbugs-11](rbugs-11.md) | 4 | utf8_iconv | all (output differs on Windows) | R-devel | `iconv(sub = "Unicode"/"c99")` names ill-formed bytes past U+10FFFF as code points | [#11](https://github.com/pedrobtz/r-bugs/issues/11) | no prior report; related to [PR#19206](https://bugs.r-project.org/show_bug.cgi?id=19206) and [PR#19207](https://bugs.r-project.org/show_bug.cgi?id=19207) | `pedrobtz/r-bugs#11` |
| [rbugs-12](rbugs-12.md) | 4 | utf8_decode | Windows x64, Windows arm64 | 4.6.2, R-devel | Windows: `nchar()` counts a character outside the BMP as 2 in native strings | [#12](https://github.com/pedrobtz/r-bugs/issues/12) | no prior report; related to [PR#19119](https://bugs.r-project.org/show_bug.cgi?id=19119) | `pedrobtz/r-bugs#12` |
| [rbugs-13](rbugs-13.md) | 4 | utf8_decode | Linux (glibc) | 4.6.2, R-devel | Linux: `nchar(allowNA = TRUE)` counts invalid UTF-8 past U+10FFFF as a character | [#13](https://github.com/pedrobtz/r-bugs/issues/13) | no prior report | `pedrobtz/r-bugs#13` |
| [rbugs-14a](rbugs-14a.md) | 3 | deparse_roundtrip | all | 4.6.2, R-devel | `deparse()` of a complex number with an NA part loses the other part's digits | [#14](https://github.com/pedrobtz/r-bugs/issues/14) | no prior report | `pedrobtz/r-bugs#14` rows with classes `NA and *` |
| [rbugs-14b](rbugs-14b.md) | 3 | deparse_roundtrip | all | 4.6.2, R-devel | `deparse()` writes a complex constant in a call as `0+1i`, which parses as a call to `+` | [#14](https://github.com/pedrobtz/r-bugs/issues/14) | no prior report | `pedrobtz/r-bugs#14` rows with classes `call with a complex constant*` |
| [rbugs-14c](rbugs-14c.md) | 3 | deparse_roundtrip | all | 4.6.2, R-devel | `deparse(c(NA_complex_, 1i))` writes `NA`, which reads back with imaginary part 0 | [#14](https://github.com/pedrobtz/r-bugs/issues/14) | no prior report | `pedrobtz/r-bugs#14` rows with classes `list`, `expression`, `complex`, `closure` |
| [rbugs-14d](rbugs-14d.md) | 3 | deparse_roundtrip | all | 4.6.2, R-devel | `deparse()` of a complex number loses a `-0` part | [#14](https://github.com/pedrobtz/r-bugs/issues/14) | no prior report | `pedrobtz/r-bugs#14` rows whose note ends "(a -0 part)" |
| [rbugs-15a](rbugs-15a.md) | 3 | deparse_roundtrip | all | 4.6.2, R-devel | A backslash in a name is not escaped by `deparse()` | [#15](https://github.com/pedrobtz/r-bugs/issues/15) | duplicate of [PR#18769](https://bugs.r-project.org/show_bug.cgi?id=18769) (CONFIRMED, open) | `pedrobtz/r-bugs#15` rows with classes `* with a backslash` |
| [rbugs-15b](rbugs-15b.md) | 3 | deparse_roundtrip | all | 4.6.2, R-devel | A backtick in a vector name is not escaped, so the output does not parse | [#15](https://github.com/pedrobtz/r-bugs/issues/15) | no prior report; related to [PR#18769](https://bugs.r-project.org/show_bug.cgi?id=18769) and [PR#15621](https://bugs.r-project.org/show_bug.cgi?id=15621) | `pedrobtz/r-bugs#15` rows with classes `names non-syntactic`, `attribute named non-syntactic` |
| [rbugs-15c](rbugs-15c.md) | 3 | deparse_roundtrip | all | 4.6.2, R-devel | A carriage return in a name comes back from `dput()`/`dget()` as a line feed | [#15](https://github.com/pedrobtz/r-bugs/issues/15) | no prior report | `pedrobtz/r-bugs#15` rows with classes `* non-printable` |
| [rbugs-15d](rbugs-15d.md) | 3 | deparse_roundtrip | all | 4.6.2, R-devel | A non-syntactic attribute name is backticked inside quotes: `structure(1, "`a b`" = 2)` | [#15](https://github.com/pedrobtz/r-bugs/issues/15) | no prior report | `pedrobtz/r-bugs#15` rows with classes `attribute named *` |
| [rbugs-15e](rbugs-15e.md) | 3 | deparse_roundtrip | all | 4.6.2, R-devel | `deparse()` mixes `\u` and octal escapes in one string, which the parser refuses | [#15](https://github.com/pedrobtz/r-bugs/issues/15) | no prior report | `pedrobtz/r-bugs#15` rows with classes `native*` and string classes |
| [rbugs-15f](rbugs-15f.md) | 3 | deparse_roundtrip | all | 4.6.2, R-devel | `deparse()` writes `\u` escapes inside backticks, which the parser refuses | [#15](https://github.com/pedrobtz/r-bugs/issues/15) | no prior report | `pedrobtz/r-bugs#15` rows with classes `symbol *` and `call function *` |
| [rbugs-15g](rbugs-15g.md) | 3 | deparse_roundtrip | all | 4.6.2, R-devel | `deparse()` of a name with invalid bytes errors with "invalid multibyte string" | [#15](https://github.com/pedrobtz/r-bugs/issues/15) | no prior report | `pedrobtz/r-bugs#15` rows with classes `* invalid` |
| [rbugs-16a](rbugs-16a.md) | 3 | deparse_roundtrip | all | 4.6.2 (fixed in R-devel) | A call to `=` deparses without parentheses: `quote(x = 1)` and `expression(x = 1)` | [#16](https://github.com/pedrobtz/r-bugs/issues/16) | fixed in R-devel [r90982](https://github.com/r-devel/r-svn/commit/6fa92ec00c562ce60e297c6319d94ce66573544a) ([PR#19352](https://bugs.r-project.org/show_bug.cgi?id=19352), REOPENED for a `source()` side effect) | `pedrobtz/r-bugs#16` rows with class `` call `=` `` |
| [rbugs-16b](rbugs-16b.md) | 3 | deparse_roundtrip | all | 4.6.2, R-devel | A named raw vector deparses as `as.raw(c(a = 0x01))`, which loses the names | [#16](https://github.com/pedrobtz/r-bugs/issues/16) | no prior report | `pedrobtz/r-bugs#16` rows with classes `names *` |
| [rbugs-16c](rbugs-16c.md) | 3 | deparse_roundtrip | all | 4.6.2, R-devel | A pairlist with an empty element deparses so that `quote()` ends up in the value | [#16](https://github.com/pedrobtz/r-bugs/issues/16) | no prior report; related to [PR#16686](https://bugs.r-project.org/show_bug.cgi?id=16686) | `pedrobtz/r-bugs#16` rows with classes `pairlist`, `pairlist, attributes` |
| [rbugs-16d](rbugs-16d.md) | 3 | deparse_roundtrip | all | 4.6.2, R-devel | `a -> function() b` deparses as `function() b <- a`, a different expression | [#16](https://github.com/pedrobtz/r-bugs/issues/16) | no prior report | `pedrobtz/r-bugs#16` rows with classes `` call `function` ``, `` call `<-` `` |
| [rbugs-16e](rbugs-16e.md) | 3 | deparse_roundtrip | all | 4.6.2, R-devel | `deparse()` puts parentheses around a compound assignment target | [#16](https://github.com/pedrobtz/r-bugs/issues/16) | no prior report | `pedrobtz/r-bugs#16` rows with classes `` call `<<-` ``, `` call `while` `` and other special forms |
| [rbugs-16f](rbugs-16f.md) | 3 | none (seen while triaging Stage 3) | all | 4.6.2 | Malformed special forms deparse as valid ones: `` `if`(1) `` becomes `if (1) NULL` | [#16](https://github.com/pedrobtz/r-bugs/issues/16) | no prior report | none: the generator does not build malformed special forms |
| [rbugs-17](rbugs-17.md) | 3 | serialize_roundtrip, deparse_roundtrip (the comparator) | all | 4.6.2, R-devel | `identical()` errors with protect stack overflow on two self-attributed environments | [#17](https://github.com/pedrobtz/r-bugs/issues/17) | no prior report; related to [PR#16441](https://bugs.r-project.org/show_bug.cgi?id=16441) | none: the generator now avoids these environments |
| [rbugs-18](rbugs-18.md) | 3 | serialize_roundtrip, deparse_roundtrip (the generator) | all | 4.6.2, R-devel | Assigning a self-attributed environment into a list overflows the C stack and kills R | [#18](https://github.com/pedrobtz/r-bugs/issues/18) | no prior report; related to [PR#16441](https://bugs.r-project.org/show_bug.cgi?id=16441) | none: the generator now avoids these environments |
| [rbugs-19](rbugs-19.md) | 5 | integer_parse, altrep_compare, compiler_eval | macOS arm64, Linux arm64, Windows arm64 (undefined behaviour everywhere; UBSan on Linux x86_64, Stage 10) | 4.6.2, R-devel | arm64: `as.integer("NaN")` is 0 instead of NA | [#19](https://github.com/pedrobtz/r-bugs/issues/19) | no prior report; patch ready: [pedrobtz/r-svn#16](https://github.com/pedrobtz/r-svn/pull/16) | `pedrobtz/r-bugs#19` |
| [rbugs-19b](rbugs-19b.md) | 5 | none (found while preparing group 3) | arm64 (the value), x86_64 (no warning) | 4.6.2, R-devel | `as.integer(complex(real = 2^31))` is `.Machine$integer.max` on arm64, `NA` without a warning on x86_64 | [#19](https://github.com/pedrobtz/r-findings/issues/19) | no prior report; patch ready: [pedrobtz/r-svn#16](https://github.com/pedrobtz/r-svn/pull/16) | none: no harness converts complex numbers to integer |
| [rbugs-20](rbugs-20.md) | 5 | integer_parse | all | 4.6.2, R-devel | `R_strtod`'s hex branch accepts strings with no hex digits or two points | [#20](https://github.com/pedrobtz/r-bugs/issues/20) | no prior report; related to [PR#18805](https://bugs.r-project.org/show_bug.cgi?id=18805) and [PR#18819](https://bugs.r-project.org/show_bug.cgi?id=18819); patch ready: [pedrobtz/r-svn#14](https://github.com/pedrobtz/r-svn/pull/14) | `pedrobtz/r-bugs#20` |
| [rbugs-21](rbugs-21.md) | 5 | integer_format | all | 4.6.2, R-devel | `sprintf()` truncates `NA_integer_` to the precision: `"%.1d"` gives `"N"` | [#21](https://github.com/pedrobtz/r-bugs/issues/21) | no prior report; patch ready: [pedrobtz/r-svn#16](https://github.com/pedrobtz/r-svn/pull/16) | `pedrobtz/r-bugs#21` |
| [rbugs-22a](rbugs-22a.md) | 5 | integer_format | all | 4.6.2, R-devel | `formatC()` right-justifies NA unless `flag` is exactly `"-"` | [#22](https://github.com/pedrobtz/r-bugs/issues/22) | no prior report; patch ready: [pedrobtz/r-svn#16](https://github.com/pedrobtz/r-svn/pull/16) | `pedrobtz/r-bugs#22` rows with note "formatC() left-justifies NA ..." |
| [rbugs-22b](rbugs-22b.md) | 5 | integer_format | all | 4.6.2, R-devel | With `big.mark`, `format()` and `formatC()` exceed the requested width | [#22](https://github.com/pedrobtz/r-bugs/issues/22) | no prior report; related to [PR#9114](https://bugs.r-project.org/show_bug.cgi?id=9114); patch ready: [pedrobtz/r-svn#16](https://github.com/pedrobtz/r-svn/pull/16) | `pedrobtz/r-bugs#22` rows with note "prettyNum() inserts big.mark after padding ..." |
| [rbugs-22c](rbugs-22c.md) | 5 | integer_format | all | 4.6.2, R-devel | With `big.mark`, `formatC()` drops the blank of the `" "` flag | [#22](https://github.com/pedrobtz/r-bugs/issues/22) | no prior report; patch ready: [pedrobtz/r-svn#16](https://github.com/pedrobtz/r-svn/pull/16) | `pedrobtz/r-bugs#22` rows with note "prettyNum() ..." and the space flag |
| [rbugs-23](rbugs-23.md) | 5 | integer_arith | all | 4.6.2, R-devel | `sum()` of several integer arguments returns double when a partial sum overflows | [#23](https://github.com/pedrobtz/r-bugs/issues/23) | no prior report; related to [PR#17372](https://bugs.r-project.org/show_bug.cgi?id=17372); patch ready: [pedrobtz/r-svn#16](https://github.com/pedrobtz/r-svn/pull/16) | `pedrobtz/r-bugs#23` |
| [rbugs-24](rbugs-24.md) | 5 | integer_format | Windows x64, Windows arm64 | 4.6.2, R-devel | Windows: `sprintf()` applies the space flag to `%o`/`%x`/`%X` | [#24](https://github.com/pedrobtz/r-bugs/issues/24) | no prior report; patch ready: [pedrobtz/r-svn#15](https://github.com/pedrobtz/r-svn/pull/15) | `pedrobtz/r-bugs#24` |
| [rbugs-24b](rbugs-24b.md) | 5 | integer_format | Windows x64, Windows arm64 | 4.6.2, R-devel | Windows: `sprintf("%-#.3o", 1L)` writes `"0001"` | [#24](https://github.com/pedrobtz/r-findings/issues/24) | no prior report; patch ready: [pedrobtz/r-svn#15](https://github.com/pedrobtz/r-svn/pull/15) | `pedrobtz/r-bugs#24` (shared with rbugs-24) |
| [rbugs-25](rbugs-25.md) | 6 | posixct_zones | macOS, Windows | 4.6.2, R-devel | `as.POSIXct(<character>)`: one time in a DST gap drops the time of day from every element | [#25](https://github.com/pedrobtz/r-bugs/issues/25) | duplicate of [PR#14845](https://bugs.r-project.org/show_bug.cgi?id=14845) (CLOSED FIXED, but the one reply calls it documented behaviour) | `pedrobtz/r-bugs#25` |
| [rbugs-26](rbugs-26.md) | 6 | posixct_zones | all | 4.6.2, R-devel | `format(<POSIXct>, "%s")` counts from the session time zone, not the object's | [#26](https://github.com/pedrobtz/r-bugs/issues/26) | no prior report | `pedrobtz/r-bugs#26` |
| [rbugs-27a](rbugs-27a.md) | 6 | posixct_utc | all | 4.6.2, R-devel | `as.character(<POSIXct>)` rounds to second 60 without carrying | [#27](https://github.com/pedrobtz/r-bugs/issues/27) | no prior report | `pedrobtz/r-bugs#27` rows with note "as.character() rounds sec to 60 ..." |
| [rbugs-27b](rbugs-27b.md) | 6 | posixct_utc | all | 4.6.2, R-devel | `as.POSIXlt()` of a time in (-5.6e-17, 0) gives `sec = 60` | [#27](https://github.com/pedrobtz/r-bugs/issues/27) | no prior report; related to [PR#17667](https://bugs.r-project.org/show_bug.cgi?id=17667) | `pedrobtz/r-bugs#27` rows with note "d - floor(d) rounds to 1 ..." |
| [rbugs-27c](rbugs-27c.md) | 6 | posixct_utc | all | 4.6.2, R-devel | `format(<POSIXct>, digits = n)` prints trailing zeros | [#27](https://github.com/pedrobtz/r-bugs/issues/27) | no prior report; related to [PR#17221](https://bugs.r-project.org/show_bug.cgi?id=17221) | `pedrobtz/r-bugs#27` rows with note "format(digits =) prints trailing zeros" |
| [rbugs-28](rbugs-28.md) | 6 | date_civil | all | 4.6.2, R-devel | Fractional `Date`: `as.POSIXct()` keeps the fraction, `as.POSIXlt()` drops it | [#28](https://github.com/pedrobtz/r-bugs/issues/28) | no prior report | `pedrobtz/r-bugs#28` |
| [rbugs-29](rbugs-29.md) | 3 | deparse_roundtrip (by accident), compiler_eval | all | 4.6.2, R-devel | The byte compiler folds `-0` to `0` in constants | [#29](https://github.com/pedrobtz/r-bugs/issues/29) | duplicate of [PR#19353](https://bugs.r-project.org/show_bug.cgi?id=19353) item 2 (UNCONFIRMED, open; the maintainer's own report) | `pedrobtz/r-bugs#29` (class `constant pool`) |
| [rbugs-30](rbugs-30.md) | 5 | integer_strtoi | Linux x86_64 (glibc 2.38 or later, R built as C23) | 4.6.2, R-devel | `strtoi()` accepts C23's `0b`/`0B` prefix on Linux | [#30](https://github.com/pedrobtz/r-bugs/issues/30) | no prior report; patch ready: [pedrobtz/r-svn#14](https://github.com/pedrobtz/r-svn/pull/14) | `pedrobtz/r-bugs#30` |
| [rbugs-31](rbugs-31.md) | 7 | compiler_eval | all | 4.6.2, R-devel | Byte-compiled `switch()` differs from `do_switch()`: an extra coercion warning, an empty default that falls through, other error messages | [#31](https://github.com/pedrobtz/r-bugs/issues/31) | no prior report; related to [PR#19425](https://bugs.r-project.org/show_bug.cgi?id=19425) and [PR#19118](https://bugs.r-project.org/show_bug.cgi?id=19118) | `pedrobtz/r-bugs#31` (class `switch`) |
| [rbugs-32](rbugs-32.md) | 7 | compiler_eval | all | 4.6.2, R-devel | Byte code makes invisible values visible: `return(x <- 1)`, and tail values at optimize level 1 | [#32](https://github.com/pedrobtz/r-bugs/issues/32) | no prior report; related to [PR#18813](https://bugs.r-project.org/show_bug.cgi?id=18813) | `pedrobtz/r-bugs#32` (aspect `visible`) |
| [rbugs-33](rbugs-33.md) | 7 | compiler_eval | all | 4.6.2, R-devel | Byte-compiled `log(x, b)` fails on a missing `b` that the interpreter takes as the default base | [#33](https://github.com/pedrobtz/r-bugs/issues/33) | no prior report | `pedrobtz/r-bugs#33` (class `log, argument missing`) |
| [rbugs-34](rbugs-34.md) | 7 | compiler_eval | all | 4.6.2, R-devel | Since R 4.6.0, interpreted `sin(-0)` (and 9 more) is `+0`; byte code gives `-0` | [#34](https://github.com/pedrobtz/r-bugs/issues/34) | no prior report; related to [PR#19286](https://bugs.r-project.org/show_bug.cgi?id=19286) (CONFIRMED, open) | `pedrobtz/r-bugs#34` (classes `sin`, `tan`, ..., `log1p`) |
| [rbugs-35](rbugs-35.md) | 8 | altrep_compare | all | 4.6.2, R-devel | `sort()`, `order()` and `sort.list()` with `na.last = NA` keep the NAs of a vector known to be sorted | [#35](https://github.com/pedrobtz/r-findings/issues/35) | no prior report | `pedrobtz/r-findings#35` |
| [rbugs-36](rbugs-36.md) | 8 | altrep_compare | all | 4.6.2, R-devel | `sort()` keeps a 1-d array's `dim` and `dimnames` unless its fast path applies, though `?sort` says all attributes but names are removed | [#36](https://github.com/pedrobtz/r-findings/issues/36) | no prior report | `pedrobtz/r-findings#36` |
| [rbugs-37](rbugs-37.md) | 8 | altrep_compare | all | 4.6.2, R-devel | `print()` of a `compact_realseq` of more than 512 elements takes the digits of its first 512 | [#37](https://github.com/pedrobtz/r-findings/issues/37) | no prior report | `pedrobtz/r-findings#37` |
| [rbugs-38a](rbugs-38a.md) | 8 | altrep_compare | all | 4.6.2, R-devel | Past 2^53 a `compact_realseq` gives other elements by region than one at a time (`unique()`, `duplicated()`) | [#38](https://github.com/pedrobtz/r-findings/issues/38) | no prior report | `pedrobtz/r-findings#38` rows whose note starts "compact_realseq_Get_region" |
| [rbugs-38b](rbugs-38b.md) | 8 | altrep_compare | all | 4.6.2, R-devel | From 2^52 the `sum()` of a `compact_realseq` is not its correctly rounded sum | [#38](https://github.com/pedrobtz/r-findings/issues/38) | no prior report | `pedrobtz/r-findings#38` rows whose note starts "compact_realseq_Sum" |
| [rbugs-39](rbugs-39.md) | 8 | altrep_compare | all | 4.6.2 only | `seq.int()` with `length.out` gives NA where a sequence reaches -2^31 | [#39](https://github.com/pedrobtz/r-findings/issues/39) | fixed in R-devel [r90933](https://github.com/r-devel/r-svn/commit/1670ac67470218ed78ded17547c839bd5ac6b2c5) | `pedrobtz/r-findings#39` |
| [rbugs-40](rbugs-40.md) | 8 | altrep_compare | all | 4.6.2 only | A wrapper of a wrapper is unusable after `serialize()`: "REFCNT on locked WRAPPER data" | [#40](https://github.com/pedrobtz/r-findings/issues/40) | duplicate of [PR#19354](https://bugs.r-project.org/show_bug.cgi?id=19354) item 1 (CLOSED FIXED; the maintainer's own report), fixed in R-devel [r90948](https://github.com/r-devel/r-svn/commit/654a9ec742a7e1b2293c4fe8dbbf441a16dde6bd) | `pedrobtz/r-findings#40` |
| [rbugs-41](rbugs-41.md) | 9 | round_signif | all | 4.6.2, R-devel | `round(x, digits)` with digits -5, -9, -11 or -15 gives a neighbour of the multiple of 10^-digits: `round(123456, -5)` is 99999.999999999985 | [#41](https://github.com/pedrobtz/r-findings/issues/41) | no prior report; related to [PR#17668](https://bugs.r-project.org/show_bug.cgi?id=17668) | `pedrobtz/r-findings#41` |
| [rbugs-42](rbugs-42.md) | 9 | round_signif | all | 4.6.2, R-devel | `signif(x, digits)` for digits 17 to 22 changes about 10% of doubles, though 17 digits name every double | [#42](https://github.com/pedrobtz/r-findings/issues/42) | no prior report; related to [PR#18889](https://bugs.r-project.org/show_bug.cgi?id=18889) | `pedrobtz/r-findings#42` |
| [rbugs-43](rbugs-43.md) | 9 | accumulators | Linux x86_64, Windows x64 | 4.6.2, R-devel | x86_64: `sum()` and `prod()` give Inf where the correctly rounded result is DBL_MAX: the long double is tested against DBL_MAX before it is rounded | [#43](https://github.com/pedrobtz/r-findings/issues/43) | no prior report | `pedrobtz/r-findings#43` |
| [rbugs-47a](rbugs-47a.md) | 10 | date_civil | all (UBSan, Linux x86_64) | R-devel | `as.POSIXlt()` of a Date past about 1e27 days casts an out-of-range remainder to `int` in `do_D2POSIXlt()` | [#47](https://github.com/pedrobtz/r-findings/issues/47) | no prior report; related to [PR#19038](https://bugs.r-project.org/show_bug.cgi?id=19038) | `pedrobtz/r-findings#47` row for `date_civil` |
| [rbugs-47b](rbugs-47b.md) | 10 | posixct_utc | all with a 64-bit `time_t` (UBSan, Linux x86_64) | R-devel | `as.POSIXlt()` of a date-time of 2^63 s or more casts it to `time_t` out of range in `localtime0()`, then decrements it | [#47](https://github.com/pedrobtz/r-findings/issues/47) | no prior report; related to [PR#19038](https://bugs.r-project.org/show_bug.cgi?id=19038) | `pedrobtz/r-findings#47` rows for `posixct_utc` |
| [rbugs-48](rbugs-48.md) | 10 | compiler_eval | all (UBSan, Linux x86_64) | R-devel | `z^y` for complex `z` casts a NaN or huge real `y` to `int` in `mycpow()` before checking its range | [#48](https://github.com/pedrobtz/r-findings/issues/48) | no prior report | `pedrobtz/r-findings#48` |
| [rbugs-49](rbugs-49.md) | 10 | compiler_eval | all (UBSan, Linux x86_64) | R-devel | `x[[i]]` with a real `i` of 2^63 or more casts it to `R_xlen_t` out of range in `get1index()` | [#49](https://github.com/pedrobtz/r-findings/issues/49) | duplicate of [PR#19051](https://bugs.r-project.org/show_bug.cgi?id=19051) (NEW, open; patch attached) | `pedrobtz/r-findings#49` |
| [rbugs-50](rbugs-50.md) | 10 | integer_arith, compiler_eval | all (UBSan, Linux x86_64) | R-devel | Integer `*` overflows `int`, which is undefined, in `R_integer_times()` before the overflow check | [#50](https://github.com/pedrobtz/r-findings/issues/50) | duplicate of [PR#19096](https://bugs.r-project.org/show_bug.cgi?id=19096) (NEW, open) | `pedrobtz/r-findings#50` |
| [rbugs-52](rbugs-52.md) | 11 | special_functions | all | 4.6.2, R-devel | `gamma()` is Inf below 2.2e-308 and 0 below -170.57, so `beta()` is Inf or NaN with a subnormal argument | [#52](https://github.com/pedrobtz/r-findings/issues/52) | no prior report; related to [PR#15075](https://bugs.r-project.org/show_bug.cgi?id=15075) (CLOSED FIXED) | `pedrobtz/r-findings#52` |
| [rbugs-53](rbugs-53.md) | 11 | special_functions | Windows x64, Windows arm64 | 4.6.2, R-devel | `lbeta()` below 1e-306 calls the C library's `lgamma()`, which mingw-w64 overflows below 1/DBL_MAX: Inf or NaN | [#53](https://github.com/pedrobtz/r-findings/issues/53) | no prior report | `pedrobtz/r-findings#53` |
| [rbugs-54](rbugs-54.md) | 11 | special_functions | all | 4.6.2, R-devel | `beta()` for a + b < 171.6 multiplies three `gammafn()` values: up to about 1600 ulps off | [#54](https://github.com/pedrobtz/r-findings/issues/54) | no prior report | `pedrobtz/r-findings#54` |
| [rbugs-55](rbugs-55.md) | 11 | bessel | all | 4.6.2, R-devel | `besselK()` is 0 past x = 705.3 and `besselI()` Inf past 709, and both `besselI()` and `besselJ()` give 0 for values down to 1e-300 | [#55](https://github.com/pedrobtz/r-findings/issues/55) | no prior report; related to [PR#2179](https://bugs.r-project.org/show_bug.cgi?id=2179) (CLOSED FIXED) and [PR#15554](https://bugs.r-project.org/show_bug.cgi?id=15554) (ASSIGNED, open) | `pedrobtz/r-findings#55` |
| [rbugs-56](rbugs-56.md) | 11 | bessel | all | 4.6.2, R-devel | `besselI()` of non-integer order loses about x·ε (5825 ulps at x = 3000); `besselK()` near 0 | [#56](https://github.com/pedrobtz/r-findings/issues/56) | no prior report; related to [PR#15529](https://bugs.r-project.org/show_bug.cgi?id=15529) (CLOSED FIXED) | `pedrobtz/r-findings#56` |
| [rbugs-57](rbugs-57.md) | 11 | distributions | all | 4.6.2, R-devel | `qnbinom()` searches a heavy tail by steps of 1 from 0 and runs for hours | [#57](https://github.com/pedrobtz/r-findings/issues/57) | no prior report; related to [PR#18095](https://bugs.r-project.org/show_bug.cgi?id=18095), [PR#19397](https://bugs.r-project.org/show_bug.cgi?id=19397), [PR#19399](https://bugs.r-project.org/show_bug.cgi?id=19399) (CLOSED FIXED) | `pedrobtz/r-findings#57` |
| [rbugs-58](rbugs-58.md) | 11 | distributions | all | 4.6.2, R-devel | `qhyper()` and `qt()` for df < 1 convert p to the lower tail and lose far upper tails and the log scale | [#58](https://github.com/pedrobtz/r-findings/issues/58) | no prior report; related to [PR#502](https://bugs.r-project.org/show_bug.cgi?id=502), [PR#6772](https://bugs.r-project.org/show_bug.cgi?id=6772), [PR#18360](https://bugs.r-project.org/show_bug.cgi?id=18360), [PR#2991](https://bugs.r-project.org/show_bug.cgi?id=2991) (CLOSED FIXED) | `pedrobtz/r-findings#58` |
| [rbugs-59](rbugs-59.md) | 11 | distributions | all | 4.6.2, R-devel | Intermediate overflow or underflow in `pweibull()`, `dweibull()`, `dcauchy()`, `dlnorm()`, `df()` and `pf()` gives 0, ±Inf or NaN | [#59](https://github.com/pedrobtz/r-findings/issues/59) | duplicate in part: the `dweibull()` cases are [PR#19264](https://bugs.r-project.org/show_bug.cgi?id=19264) (UNCONFIRMED, open); related to [PR#9080](https://bugs.r-project.org/show_bug.cgi?id=9080), [PR#15162](https://bugs.r-project.org/show_bug.cgi?id=15162) (CLOSED FIXED) | `pedrobtz/r-findings#59` |
| [rbugs-60](rbugs-60.md) | 11 | distributions | all | 4.6.2, R-devel | `df()` loses n when n ≪ m (1% off); `qf()` cancels in `1/qbeta - 1` and gives 0 | [#60](https://github.com/pedrobtz/r-findings/issues/60) | no prior report | `pedrobtz/r-findings#60` |
| [rbugs-61](rbugs-61.md) | 11 | distributions | all | 4.6.2, R-devel | `dnbinom(mu =)` is up to 3.7e7 ulps off for x < 1e-10·size; `dhyper()`/`phyper()` 500 to 2000 ulps | [#61](https://github.com/pedrobtz/r-findings/issues/61) | no prior report | `pedrobtz/r-findings#61` |
| [rbugs-62](rbugs-62.md) | 11 | distributions | all | 4.6.2, R-devel | TOMS 708 far tails on the log scale (`pbeta`, `pbinom`, `pnbinom`, `pf`) and the quantiles that invert them; one `qbeta()` is NaN | [#62](https://github.com/pedrobtz/r-findings/issues/62) | no prior report; related to [PR#16332](https://bugs.r-project.org/show_bug.cgi?id=16332) (ASSIGNED, open) | `pedrobtz/r-findings#62` |
| [rbugs-63](rbugs-63.md) | 11 | distributions | all | 4.6.2, R-devel | `qgamma()` and `qchisq()` take one Newton step and stop about 1e-11 off | [#63](https://github.com/pedrobtz/r-findings/issues/63) | no prior report; related to [PR#2214](https://bugs.r-project.org/show_bug.cgi?id=2214), [PR#11030](https://bugs.r-project.org/show_bug.cgi?id=11030), [PR#12324](https://bugs.r-project.org/show_bug.cgi?id=12324) (CLOSED FIXED) | `pedrobtz/r-findings#63` |
| [rbugs-64](rbugs-64.md) | 11 | distributions | Windows x64 | 4.6.2, R-devel | nmath's `pow()` calls bypass `R_pow()`'s `powl()` workaround for mingw-w64's `pow()`: `dgeom()` 175703 ulps off | [#64](https://github.com/pedrobtz/r-findings/issues/64) | no prior report; related to [PR#18642](https://bugs.r-project.org/show_bug.cgi?id=18642) (CLOSED FIXED) and [PR#19330](https://bugs.r-project.org/show_bug.cgi?id=19330) (CONFIRMED, open) | `pedrobtz/r-findings#64` |
| [rbugs-66](rbugs-66.md) | 12 (pause) | distributions | all | 4.6.2, R-devel | `qt()` is about 1e-9 off in the far lower log tail for df above 1e5 (recorded during the pause, not investigated) | [#66](https://github.com/pedrobtz/r-findings/issues/66) | not checked | `pedrobtz/r-findings#66` |
| [rbugs-67](rbugs-67.md) | after 12 | distributions | macOS x86_64 (others expected) | 4.6.2 | `qgamma()` and `qchisq()` give `-Inf`, `NaN` or `Inf` in upper log tails below about -1e206 | [#67](https://github.com/pedrobtz/r-findings/issues/67) | no prior report found | `pedrobtz/r-findings#67` |
| [rbugs-68](rbugs-68.md) | after 12 | exact_tests | all | 4.6.2, R-devel | `ansari.test()`'s exact upper tail is `1 - pansari()`: small p-values come out as 0 or wrong | [#68](https://github.com/pedrobtz/r-findings/issues/68) | no prior report found | `pedrobtz/r-findings#68` |
| [rbugs-69](rbugs-69.md) | after 12 | exact_tests | all | 4.6.2, R-devel | `qwilcox()` and `qsignrank()` are wrong for p below about 1e-15 and in small upper tails | [#69](https://github.com/pedrobtz/r-findings/issues/69) | no prior report found | `pedrobtz/r-findings#69` |
| [rbugs-70](rbugs-70.md) | after 12 | exact_tests | macOS arm64, Windows arm64 | 4.6.2, R-devel | `ks.test()`'s exact p-value is 0 when the samples do not overlap: D sums to 1 + 2^-52 | [#70](https://github.com/pedrobtz/r-findings/issues/70) | no prior report found | `pedrobtz/r-findings#70` |

R-devel means the CI jobs' R-devel, r91149 or later; for Stage 10, the
sanitized build of r91162; for Stage 11, r91153 to r91163.

## Not R bugs

- **The Windows UCRT's `strtod()`** is not correctly rounded on strings
  of more than about 768 significant digits, on x64 and arm64: a string
  just above a tie rounds as the tie, and some 5000-digit strings are
  several ulps off. Found by `decimal_parse`'s exact arithmetic as
  `strtod: oracle` in Stage 2 (PR #5). The harness corrects the oracle
  (see its header); nothing goes to r-bugs.
- **The `strtod()` of macOS** (Apple Libc's `strtofp.c`, since macOS
  13.3) fails an assertion and aborts the process on some long decimal
  strings next to a halfway point between two doubles (the shortest
  found has 58 significant digits): `Assertion failed: ((numerator.msw <
  denominator.lsw) || (denominator.msw < numerator.lsw)), function
  divideMPByMP, file strtofp.c, line 1390`. Seen on macOS 27.2.1, arm64
  and x86_64 (Rosetta), while preparing group 1's patch (see
  pedrobtz/r-findings `2026-12/group-1-number-parsing.md` (private)).
  The patch keeps R from passing it more than 26 digits. It is for
  Apple, not R. The oracle's `strtod()` met it too: in run
  [51931258278](https://github.com/pedrobtz/base-r-fuzz/actions/runs/51931258278)
  (macOS arm64, R-devel) the fuzzer reached such a string and the
  assertion killed `decimal_parse`, which was reported as "the harness
  did not run" with every other finding of the run lost
  ([#20](https://github.com/pedrobtz/base-r-fuzz/issues/20)).
  `oracle::c_strtod()` now gives `strtod()` at most 26 significant
  digits on every platform and brackets longer decimals exactly, as the
  patch does. The 241-digit string from the group 1 report is a
  `decimal_parse` corpus seed and an oracle self-test.
- **The Windows UCRT's `strtod()` breaks a 23-digit tie away from
  even**, on x64 and arm64: `28373004286549986328.125e-6` is exactly
  halfway between two doubles, and the UCRT gives the odd one
  (`0x42b9ce1ad77a55fd`; ties-to-even is `...5fc`). R's own parser on
  arm64 gives the same wrong double (rbugs-4a), so on Windows arm64 R
  and the oracle agreed and `decimal_parse` missed it until Stage 9
  compared the platforms. On
  Windows the harness now checks every decimal's `strtod()` by exact
  arithmetic (see its header).
- **The Windows x64 C library's `asinh()`** is one ulp off at 1:
  `asinh(1)` is `0x1.c34366179d426p-1`, and the correctly rounded value
  is `...427`, which the other three platforms give. C11 5.2.4.2.2p6
  leaves the accuracy of `<math.h>` to the implementation, so
  `compiler_eval` marks programs that call a C library function as a
  documented platform difference.
- **Harness and oracle mistakes** found so far are listed in the pull
  requests that fixed them: PR #6 (a `vapply()` names attribute in the
  `substr()` check; a Table 3-7 predicate in the oracle test), PR #7
  (the byte compiler's `-0` folding, now rbugs-29, made a decoder
  nondeterministic), PR #9 (date arithmetic compared as exact, an
  off-by-one in the oracle's floor, an integer/double `identical()`),
  PR #14 (`paste0(".c", integer(0))` is `".c"`; a constant-pool
  check that wanted a sign-only difference, though `1 %/% -0` is
  `-Inf`; a value or visibility difference counted when one side
  failed), PR #17 (on Windows the oracle's `snprintf()` rounded
  exact ties away from zero, where C and trio round them to even,
  issue #19) and PR #21 (copying the vector under test with `writeBin()`
  asked for a writable data pointer, which clears a wrapper's
  sortedness, and hid the `na.last = NA` bug, so the ALTREP vector is
  now built anew for every check; `attributes<-` wraps any referenced
  vector, so the "ordinary" copy was a `wrap_real`, and the copy sets
  attributes one `attr<-` at a time; `writeBin()` refuses a 1-d array;
  arithmetic past 2^53, where `seq.int()` derives a rounded `to`;
  `scipen` below -9 is clamped with a warning; one bug in a step gave a
  fingerprint to every check after it, so steps are compared one at a
  time; the fingerprints split one bug by the direction of a sort, the
  no-NA flag and every combination of edges, 58 of them for six bugs,
  so a class now names one edge) and PR #24 (Stage 9: the output hasher
  recursed for ever on a named list's attributes, so every list hashed
  as the same error; it serialized R's own vectors, which raised
  rbugs-40 for a wrapper of a wrapper in R 4.6.2; and inputs that should
  be the same everywhere were not: `compiler_eval`'s constant pool and
  `r_value.R`'s 0.1 were parsed from decimal text, which arm64 parses
  otherwise (rbugs-4a), `r_value.R` scaled decimal doubles by `10^k`,
  which is the C library's `pow()`, wrote code constants with
  `sprintf("%.15g")` and parsed them back (rbugs-4a, rbugs-4b), and
  translated latin1 identifiers with CP1252's undefined bytes, so
  they are now built from bits, by exact IEEE steps and without those
  bytes), and Stage 11's pull request (a value within its tolerance
  that was not bit for bit the MPFR reference was not marked
  documented, so 239 last-bit differences between C libraries came out
  as unexplained platform differences), and PR #45 (`serialize_roundtrip`
  looked for subnormals with `vapply()` on a list of class "Date", whose
  `as.list()` method set the class of an environment in the list, so the
  value changed between two `serialize()` calls).
- **C library accuracy that R does not depend on for a result** is not
  a finding: `harnesses/lib/maths.R` accepts any value within the
  tolerance, so last-bit differences between libms pass. Where a C
  library defect does change R's result past the tolerance, and R
  could avoid it, it is an R bug: rbugs-53 (mingw-w64's `lgamma()`)
  and rbugs-64 (mingw-w64's `pow()`).

## Documented behaviour left out

Stage 10, sanitized R (`scripts/sanitised-r.sh`, `scripts/run.R`):
`findings/sanitizer-exclusions.tsv` lists reports that are not R bugs.
It is empty: no report so far is a false positive. What the sanitizers
are not asked to check, with the reasons:

- `float-divide-by-zero` is not enabled: WRE 4.3.4 says it "is
  undesirable for use with R", whose doubles follow IEC 60559.
- LeakSanitizer is off (`detect_leaks=0`), as are
  `detect_odr_violation` and `alloc_dealloc_mismatch`: CRAN's settings
  (WRE 4.3.3, BDR's memtests README). R leaves memory for the system
  at exit, so every run would end in a leak report.
- `allocator_may_return_null=1`, so a huge allocation reaches R's own
  error (zufuzz's `sanitizer_options()`).
- The C stack is raised to 40 MB (WRE 4.3.3), so ASan's larger frames
  do not stop deep recursion sooner than on an unsanitized R.
- The comment at `src/main/arithmetic.c:358` ("UBSAN will warn if this
  overflows") was not taken as an exclusion: PR#19096 is open about it,
  so it is rbugs-50.

Differences that R's help documents are dropped where they are
documented, with the citation in the harness:

- `harnesses/utf8_iconv.R`, the `documented` table: macOS iconv passes
  surrogates and sequences past U+10FFFF through, glibc passes forms
  past U+10FFFF from UTF-8 to UTF-8 (`?iconv`), and on Windows CP1252's
  undefined bytes and win_iconv's best fit to latin1 (`?Encoding`,
  `?iconv`).
- `harnesses/deparse_roundtrip.R` and `harnesses/lib/r_value.R`:
  closures' environments, NaN payloads, complex numbers with a
  non-finite part, latin1 marks, attribute order, formulas, names on
  1-d arrays, all-`NULL` dimnames, and on Windows `dput()`'s CRLF and
  CP1252's undefined bytes.
- `harnesses/serialize_roundtrip.R`: decimal ASCII saves (`?save`) and
  NaN payloads in both ASCII forms.
- `harnesses/decimal_parse.R`: only the syntax both C99 and
  `?NumericConstants` document; the UCRT correction above.
- `harnesses/double_format.R`: past 17 significant digits C
  (7.21.6.1) only requires a value between the 17-digit neighbours.
- `harnesses/posixct_zones.R` (Stage 6): ambiguous local times whose
  two instants share `isdst` are accepted either way
  (`?DateTimeClasses`).
- `harnesses/compiler_eval.R` (Stage 7): condition calls (`?conditions`),
  which NaN comes out, NA or another (`?Arithmetic`, `?NA`), and the
  first class of a missing argument's error, `evalError` interpreted
  and `getvarError` compiled (R 4.5.0's NEWS, R's
  `tests/reg-tests-1e.R`).
- `harnesses/altrep_compare.R` (Stage 8): `sum()` of a `compact_realseq`
  when it is the correctly rounded exact sum (`?sum`: extended-precision
  accumulators are "possibly platform-dependent"), the type of
  `seq.int()` and `seq()` (`?seq`: "programmers should not rely on
  which"), whether a result is ALTREP and the loss of a wrapper's
  metadata, the options a deferred conversion records (R 3.6.0's NEWS on
  `OutDec`), the values of sequences past 2^53, and Quicksort's order of
  ties (`?sort`), which is not generated.
- Stage 9, the comparison of platforms (`scripts/compare.R`): an output
  is left out on a platform where the harness marks it documented. NA
  against NaN (`?NA`) is left out everywhere. The marks:
  - `harnesses/accumulators.R`: the width of `sum()`'s, `prod()`'s,
    `cumsum()`'s, `mean()`'s and `var()`'s accumulator (`?sum`:
    "possibly platform-dependent"; `?.Machine`'s Note), and the
    products clang fuses into `var()`'s sum on arm64 (C11 6.5p8,
    `FP_CONTRACT`).
  - `harnesses/date_civil.R` and `harnesses/posixct_utc.R`: the text of
    years outside 1000..9999 (`?strptime`, "Printing years": Linux/glibc
    does not pad years 0 to 999).
  - `harnesses/posixct_zones.R`: `as.POSIXct()` of nonexistent and
    ambiguous local times (`?as.POSIXlt`: "OS-specific").
  - `harnesses/integer_format.R`: `sprintf()` of NA under the "0" or " "
    flag (`?sprintf`: the "0" flag on strings "zero-pads on some
    platforms and is ignored on others"; macOS writes `00NA`).
  - `harnesses/double_format.R` and `harnesses/serialize_roundtrip.R`:
    the form of `%a` (`?sprintf`: "not uniquely defined", subnormals
    "very platform-dependent"; glibc writes `0x0.8p-1022`, others
    `0x1p-1023`), in `sprintf("%a")`, `deparse(control = "hexNumeric")`
    and `serialize(ascii = NA)`, found in the stream's text when the
    subnormal is inside an environment.
  - `harnesses/compiler_eval.R`: `%%` with complete loss of accuracy
    (`?Arithmetic`: "may be platform-dependent"), the quotation
    marks of messages, compared as ASCII (`?sQuote`), and programs that
    call a C library function such as `exp()`, `asinh()` or `lgamma()`
    (C11 5.2.4.2.2p6: their accuracy is implementation-defined).
  - `harnesses/deparse_roundtrip.R`: values with a non-ASCII name,
    which Linux may leave unquoted where macOS and Windows backquote it
    (`?make.names`: what is a letter "depends on the current locale"),
    and the `%a` text of a subnormal under `"exact"` and `"all"`, as
    for `%a` below.
  - `harnesses/decimal_parse.R`: on Windows, the reference is corrected
    where the UCRT's `strtod()` is wrong (see "Not R bugs"), before it
    is recorded.
  - `harnesses/round_signif.R`: ties and the digits past the ones
    asked for (`?Round`: "round(0.15, 1) could be either 0.1 or 0.2"),
    so only results that need no tie are checked.
