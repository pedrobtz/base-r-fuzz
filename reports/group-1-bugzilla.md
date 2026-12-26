# Group 1: Bugzilla fields

Everything to enter on <https://bugs.r-project.org>, field by field, in
filing order. Each block is the exact text for one field. Background and
evidence are in [group-1-number-parsing.md](group-1-number-parsing.md)
and [pedrobtz/r-svn#14](https://github.com/pedrobtz/r-svn/pull/14).

Before starting, check the CI state of pedrobtz/r-svn#14, and decide on
crediting PR#19091's reporter (see "Before filing" in the report).

## Step 1: comment on PR#19091

Open <https://bugs.r-project.org/show_bug.cgi?id=19091>. Leave
every status field as it is.

### 1a. Attachments (before the comment)

Use "Add an attachment" once per file, in this order. For each: tick
"patch", which sets the content type.

<!-- markdownlint-disable MD013 -->
- File: `group-1-0001-R_strtod-round-correctly-where-long-double-is-double.diff`

  Description:

  ```text
  R_strtod(): round correctly where long double is double (PR#19091)
  ```

- File: `group-1-0002-R_strtod-round-correctly-on-every-platform-PR-19091-.diff`

  Description:

  ```text
  R_strtod(): round correctly on every platform (PR#19091 comment 8)
  ```

- File: `group-1-0003-R_strtod-long-digit-strings-and-hexadecimal-rounding.diff`

  Description:

  ```text
  R_strtod(): long digit strings and hexadecimal rounding (PR#19353)
  ```
<!-- markdownlint-enable MD013 -->

### 1b. Additional Comments

```text
Patches for this report and for comment 8, against trunk r91158, as
three commits (attached; apply in order):

  0001  where long double is double: this report as filed
  0002  every platform: the x87 double rounding of comment 8
  0003  long digit strings and hexadecimal input (PR#19353 item 1);
        hexadecimal input of more than 53 bits was rounded twice too

With them, R_strtod5() returns the nearest double, ties to even, for
every decimal and hexadecimal input on all platforms.

As comment 9 suggests, it uses the C library's strtod(), but only on
strings R has parsed and rebuilt: at most 26 significant digits and an
exponent, with no decimal point.  So LC_NUMERIC does not matter, and R
still decides what it accepts.

  - digits up to 2^53 - 1 and exponent within +/-22: one multiplication
    or division in double, which rounds once
  - otherwise up to 26 significant digits: strtod()
  - more digits: the number lies strictly between t and t + 1 (scaled),
    t its first 25 digits.  If those two convert to the same double, so
    does the number.  Otherwise (rarely) it is compared exactly with the
    halfway point between the two doubles, from their exact decimal
    expansions (snprintf "%.766e"), ties to even.

Why not give strtod() the whole string: the strtod() of macOS (Libc's
strtofp.c, since macOS 13.3) fails an assertion and aborts the process
on some long strings next to a halfway point, such as this 241-digit
one, which is in the tests:

  x <- paste0("8.742502065409320310132526336969440795710003427145462965015937",
              "06423657579722735873694689936307499846460891715336915016375574",
              "62923297114559979738989714163846474040290200237152056271923046",
              "00660971436454360627976711839437484741210937500000000001e-77")

  Assertion failed: ((numerator.msw < denominator.lsw) ||
  (denominator.msw < numerator.lsw)), function divideMPByMP, file
  strtofp.c, line 1390.

Strings of 26 or fewer significant digits cannot trigger it.  The
UCRT's strtod() ignores digits after the 768th.

?NumericConstants said "one of the nearest representable numbers", so
the x86_64 errors of comment 8 were arguably documented.  0002 makes it
the nearest on every platform, and the help page now says so.

Checked against correctly rounded results (macOS strtod(), and Python
for strings near halfway points) on over 2 million strings.  R_strtod5()
was built with long double as double (arm64) and as the x87 type
(x86_64 under Rosetta 2).  Strings converted wrongly:

                                          before            after
                                        arm64   x86_64   arm64  x86_64
  random doubles, %.17g (200,000)     167,080        0       0       0
  random doubles, %.15g (200,000)     164,275      110       0       0
  1-8 digit integers, e-330..e300     159,556      110       0       0
  comment 8's %.16f strings (200,000)       0       23       0       0
  halfway points, exact or +/- a far
    digit (60,000)                     59,237   28,765       0       0
  hexadecimal, 1-30 digits (200,000)    9,984       34       0       0

Each commit has a regression test in tests/reg-tests-1e.R and a NEWS
entry.  make check-devel passes on macOS arm64 (but for png(), which
that build lacks).  The checks on Windows
x86_64 and aarch64 and on Linux are in
https://github.com/pedrobtz/r-svn/pull/14
```

After saving, note the number of the new comment (shown as "Comment NN").
Step 2 needs it.

## Step 2: comment on PR#19353

Open <https://bugs.r-project.org/show_bug.cgi?id=19353>. No attachment.
Replace `NN` with the comment number from step 1.

### Additional Comments

```text
Item 1 is fixed by patches 0002 and 0003 on PR#19091 (comment NN).
They supersede the digit cap of https://github.com/r-devel/r-svn/pull/518.

0002 converts every decimal number whose digits exceed 2^53 - 1 from
its digit string, so the accumulator's overflow no longer matters.
0003 does the same for hexadecimal mantissas.  It also adds this
item's tests: 310 to 20000 digits, decimal and hexadecimal, through
as.numeric(), the parser, scan() and type.convert().

Item 2 (the byte compiler's -0) is unaffected.
```

## Step 3: new report for rbugs-20 and rbugs-30

Open <https://bugs.r-project.org/enter_bug.cgi?product=R>.

| Field | Value |
| --- | --- |
| Product | R |
| Component | Low-level |
| Version | R-devel (trunk) |
| Hardware | All |
| OS | All |
| Severity | normal |
| See Also | 19091 |

### Summary

<!-- markdownlint-disable MD013 -->

```text
R_strtod() accepts "0x." and "0x1.8.8"; strtoi() accepts C23's 0b prefix with glibc >= 2.38
```
<!-- markdownlint-enable MD013 -->

### Description

```text
Two small input-syntax bugs, found by differential fuzzing, in R-devel
r91158 and R 4.6.2.

1. R_strtod() (as.numeric, scan, type.convert, the parser) accepts
   hexadecimal input with no digit, or with a second point:

     as.numeric(c("0x ", "0x.", "0xp3", "0x1.8.8", "0x1..8"))
     ## [1]  0.0  0.0  0.0 24.5  1.5     NA expected, as C's strtod()
     0x.                                ## parses, as 0

   Nothing checks that a hex digit was read, and a second point
   restarts the count of fractional digits.  The lexer counts the point
   as a digit.  ?NumericConstants ("a non-empty sequence from
   0-9 a-f A-F .") read literally admits "0x.", but C99 does not.

2. strtoi() passes strtol() through.  With glibc 2.38 or later and R
   built as C23 (the default with GCC 15), strtol() accepts C23's 0b
   prefix:

     strtoi("0b101")       ## 5 on Debian testing or Ubuntu 26.04;
     strtoi("0b101", 2L)   ## NA on macOS and Windows

   ?strtoi gives only the octal and hexadecimal prefixes.

Patches (attached; against r91158, after the three on PR#19091, as
they share lines of NEWS.Rd, reg-tests-1e.R and util.c):

  0004  a hex digit is required, and a second point ends the number,
        as in C99; gram.y/gram.c no longer count the point; the
        wording of ?NumericConstants
  0005  strtoi() gives NA for a 0b or 0B prefix in bases 0 and 2 on
        all platforms, as before C23; ?strtoi says so

Each has a regression test and a NEWS entry:
https://github.com/pedrobtz/r-svn/pull/14
```

### Attachments

The new-bug form takes one attachment. Attach the first file there, then
the second with "Add an attachment" on the new report. Tick "patch" for
each.

<!-- markdownlint-disable MD013 -->
- File: `group-1-0004-R_strtod-hexadecimal-numbers-need-a-digit-and-end-at.diff`

  Description:

  ```text
  R_strtod(): hexadecimal numbers need a digit, and end at a second point
  ```

- File: `group-1-0005-strtoi-do-not-accept-C23-s-binary-prefix-0b.diff`

  Description:

  ```text
  strtoi(): do not accept C23's binary prefix 0b
  ```
<!-- markdownlint-enable MD013 -->

## After filing

Record the new report's number and the two comment numbers in
[findings/README.md](../findings/README.md) (rows rbugs-4a, 6, 7, 20 and
30) and on the r-bugs issues.
