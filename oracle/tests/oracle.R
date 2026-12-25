# The oracle is the referee, so check it on every platform before any
# harness relies on it. The expected values are exact: correctly rounded
# formatting and parsing give exactly these.
library(oracle)

bits <- function(x) paste(format(writeBin(x, raw(), endian = "big")), collapse = "")
check <- function(ok, what) if (!isTRUE(ok)) stop("oracle self-test failed: ", what)

check(identical(c_snprintf("%.17g", 0.1), "0.10000000000000001"), "%.17g of 0.1")
check(identical(c_snprintf("%.0f", 2^53 - 1), "9007199254740991"), "%.0f of 2^53 - 1")
check(identical(c_snprintf("%.20e", 0.1), "1.00000000000000005551e-01"), "%.20e of 0.1")
check(identical(c_snprintf("%.17g", 5e-324), "4.9406564584124654e-324"), "%.17g of the least subnormal")
check(identical(bits(c_strtod("1.8000000000000003")), "3ffcccccccccccce"), "strtod of 1.8000000000000003")
check(identical(bits(c_strtod("1e300")), "7e37e43c8800759c"), "strtod of 1e300")
check(identical(c_strtod("1.7976931348623157e+308"), .Machine$double.xmax), "strtod of DBL_MAX")
check(identical(bits(c_strtod("2.2250738585072009e-308")), "000fffffffffffff"), "strtod of 2.2250738585072009e-308")
check(is.na(c_strtod("1.5x")), "a partial parse is NA")
check(inherits(try(c_snprintf("%s", 1), silent = TRUE), "try-error"), "a non-float format is refused")

cat("oracle self-test passed:", R.version.string, R.version$platform, "\n")
