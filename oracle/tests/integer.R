# The Stage 5 oracle: strtol() and integer snprintf(). Expected values
# are from the C standard (C17 7.22.1.4 and 7.21.6.1).
library(oracle)

check <- function(ok, what) if (!isTRUE(ok)) stop("oracle self-test failed: ", what)

check(identical(c_strtol("2147483647", 10L), 2147483647), "strtol of INT_MAX")
check(identical(c_strtol(" -0x7fffffff", 16L), -2147483647), "strtol with blanks, sign and 0x")
check(identical(c_strtol("0x1A", 0L), 26), "strtol base 0 hex")
check(identical(c_strtol("077", 0L), 63), "strtol base 0 octal")
check(identical(c_strtol("zz", 36L), 1295), "strtol base 36")
check(is.na(c_strtol("12 ", 10L)), "a partial parse is NA")
check(is.na(c_strtol("", 10L)), "no digits is NA")
check(is.na(c_strtol("0x", 16L)), "0x without a hex digit converts only the 0")
check(is.na(c_strtol(strrep("9", 30), 10L)), "overflow is NA")
check(inherits(try(c_strtol("1", 1L), silent = TRUE), "try-error"), "base 1 is refused")

check(identical(c_snprintf_int("%d", -2147483647L), "-2147483647"), "%d of -INT_MAX")
check(identical(c_snprintf_int("%+08d", 42L), "+0000042"), "%+08d")
check(identical(c_snprintf_int("%-6i", 7L), "7     "), "%-6i")
check(identical(c_snprintf_int("% .3d", 5L), " 005"), "% .3d")
check(identical(c_snprintf_int("%.0d", 0L), ""), "%.0d of 0 is empty")
check(identical(c_snprintf_int("%x", -1L), "ffffffff"), "%x of -1")
check(identical(c_snprintf_int("%#X", 255L), "0XFF"), "%#X")
check(identical(c_snprintf_int("%#o", 8L), "010"), "%#o")
check(identical(c_snprintf_int("%d", NA_integer_), NA_character_), "NA gives NA")
check(inherits(try(c_snprintf_int("%f", 1L), silent = TRUE), "try-error"), "a float format is refused")

cat("oracle integer self-test passed:", R.version.string, R.version$platform, "\n")
