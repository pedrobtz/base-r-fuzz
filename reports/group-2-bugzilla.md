# Group 2: Bugzilla fields

Everything to enter on <https://bugs.r-project.org>, field by field, in
filing order. Each block is the exact text for one field. Background and
evidence are in
[group-2-windows-formatting.md](group-2-windows-formatting.md) and
[pedrobtz/r-svn#15](https://github.com/pedrobtz/r-svn/pull/15).

Before starting, check the CI state of pedrobtz/r-svn#15, and decide
whether to keep the paragraph on rbugs-4d (see "Before filing" in the
report).

## Step 1: new report for rbugs-4b, rbugs-4c, rbugs-24 and rbugs-24b

Open <https://bugs.r-project.org/enter_bug.cgi?product=R>.

| Field | Value |
| --- | --- |
| Product | R |
| Component | Windows GUI / Window specific |
| Version | R-devel (trunk) |
| Hardware | All |
| OS | Windows 64-bit |
| Severity | normal |
| See Also | 19091 |

Hardware is All because the bugs are on both x86_64 and aarch64
Windows. See Also points to PR#19091, where group 1 fixes the parsing
half of `as.numeric(sprintf("%.17g", x)) == x` on Windows arm64.

### Summary

<!-- markdownlint-disable MD013 -->

```text
Windows: sprintf() and format() digits wrong past the 15th; %a, "% x" and "%-#.3o" differ from C99 (trio)
```
<!-- markdownlint-enable MD013 -->

### Description

```text
Four bugs in trio, the printf that R uses on Windows only (trioremap.h:
sprintf(), format(), formatC(), print(), deparse(), as.character()), in
R-devel r91161 and R 4.6.2, on x86_64 and aarch64.  Found by
differential fuzzing against the C library.

1. Decimal digits are wrong from about the 16th significant one.
   TrioWriteDouble() scales the number and takes its digits in long
   double, which is double on aarch64, and not wide enough with the x87
   type of x86_64 either:

     sprintf("%.17g", 0.1)       ## aarch64: "0.1"
     sprintf("%.0f", 2^53 - 1)   ## aarch64: "9007199254740992"
     format(0.1, digits = 17)    ## aarch64: "0.10000000000000000"
     sprintf("%.0f", 1e23)       ## aarch64: "009909909909909904206802"
                                 ## x86_64:  "99999999999999991618642"
                                 ## C:       "99999999999999991611392"

   Of 100,000 random doubles, sprintf("%.17g") differs from glibc's for
   289 on x86_64 and 77,576 on aarch64.

2. %a can write a leading 0 or 2 next to a power of 16:

     sprintf("%a", .Machine$double.xmax)
     ## aarch64: "0x0.fffffffffffff8p+1024"; C: "0x1.fffffffffffffp+1023"
     sprintf("%a", 2^-1008)      ## x86_64: "0x2p-1009"; C: "0x1p-1008"

   The exponent came from log10(x) / log10(16), which can round to the
   wrong side of an integer.  The values are right, but C requires a
   nonzero leading digit, and glibc writes 1.  Of 112,225 doubles, %a
   differs from glibc's for 1,022 on aarch64 and 64 on x86_64.

3. The space flag applies to %o, %x and %X, which C99 gives it, like +,
   for signed conversions only:

     sprintf("% x", 255L)    ## " ff"; C: "ff"

4. With the - flag, %#o writes its 0 in front of the precision's zeros:

     sprintf("%-#.3o", 1L)   ## "0001"; C: "001"

Patches (attached; against r91161, in order; they share only context
lines of NEWS.Rd, reg-tests-1e.R and sprintf.Rd):

  0001  decimal conversions (%e, %f, %g) of finite doubles go to the
        UCRT's __stdio_common_vsprintf(), which is exact, with standard
        rounding and a C locale.  trio already rounds exact ties to
        even, and the UCRT does too when asked, which mingw-w64 before
        v13 does not do; the C locale keeps the decimal point '.'.
        trio keeps %a, Inf and NaN, and its own extensions.
  0002  %a: the scaled number is brought into [1, 16) by exact
        multiplication or division by 16 before the leading digit is
        written; the exponent's digits, also counted with a logarithm,
        are counted in integers
  0003  the space flag is cleared for unsigned conversions, as + was
  0004  %#o's 0 is decided from the precision, not from 'count', which
        is 0 when left adjusting

?sprintf now says what the space flag and # do for o, x and X.

With them, sprintf("%.17g") and sprintf("%a") give glibc's strings for
all of those doubles on both Windows architectures, and with the
patches on PR#19091 as.numeric() gives each double back.  On Windows
x86_64 sprintf("%.17g") of 10^6 doubles takes 0.9 s instead of 2.3;
on aarch64 0.73 s instead of 0.64.  trio built on its own (arm64, and
x86_64 under Rosetta 2) now writes every flag, width and precision of
%d, %i, %o, %x and %X as the C library does (101,642 of 301,056
differed).

Not fixed: trio's %a with a precision is not correctly rounded.  Ties
go away from zero, as in sprintf("%.1a", 0x1.28p0), "0x1.3p+0" (C:
"0x1.2p+0"), and on aarch64 a carry into the leading digit adds a unit
to the last one: sprintf("%.5a", 0x1.fffffffffffffp+234) gives
"0x2.00001p+234".  R does not use %a with a precision itself.  The
UCRT with standard rounding gets both right, so 0001 could send these
conversions to it too.

Each patch has a regression test in tests/reg-tests-1e.R and a NEWS
entry.  make check-all passes on Windows x86_64 and aarch64, and make
check on Linux: https://github.com/pedrobtz/r-svn/pull/15
```

### Attachments

The new-bug form takes one attachment. Attach the first file there,
then the other three, in order, with "Add an attachment" on the new
report. Tick "patch" for each, which sets the content type.

<!-- markdownlint-disable MD013 -->
- File: `group-2-0001-sprintf-format-exact-digits-on-Windows-trio.diff`

  Description:

  ```text
  sprintf(), format(): exact digits on Windows (trio)
  ```

- File: `group-2-0002-sprintf-a-always-a-leading-1-on-Windows-trio.diff`

  Description:

  ```text
  sprintf("%a"): always a leading 1 on Windows (trio)
  ```

- File: `group-2-0003-sprintf-no-space-flag-for-o-x-and-X-on-Windows-trio.diff`

  Description:

  ```text
  sprintf(): no space flag for %o, %x and %X on Windows (trio)
  ```

- File: `group-2-0004-sprintf-no-extra-zero-for-.-n-o-on-Windows-trio.diff`

  Description:

  ```text
  sprintf(): no extra zero for %-#.<n>o on Windows (trio)
  ```
<!-- markdownlint-enable MD013 -->

## After filing

Record the new report's number in
[findings/README.md](../findings/README.md) (rows rbugs-4b, 4c, 24 and
24b), in the four notes, and on issues #4 and #24 of
pedrobtz/r-findings.
