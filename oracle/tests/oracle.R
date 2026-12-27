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
# Exact ties round to even (issue #19: the UCRT's legacy rounding does not).
check(identical(c_snprintf("%.0f", c(0.5, 1.5, 2.5, -2.5)), c("0", "2", "2", "-2")), "%.0f of exact ties")
check(identical(c_snprintf("%.2f", c(0.125, 0.375)), c("0.12", "0.38")), "%.2f of exact ties")
check(identical(c_snprintf("%.3e", 1.0625), "1.062e+00"), "%.3e of an exact tie")
check(identical(bits(c_strtod("1.8000000000000003")), "3ffcccccccccccce"), "strtod of 1.8000000000000003")
check(identical(bits(c_strtod("1e300")), "7e37e43c8800759c"), "strtod of 1e300")
check(identical(c_strtod("1.7976931348623157e+308"), .Machine$double.xmax), "strtod of DBL_MAX")
check(identical(bits(c_strtod("2.2250738585072009e-308")), "000fffffffffffff"), "strtod of 2.2250738585072009e-308")
check(is.na(c_strtod("1.5x")), "a partial parse is NA")
# Stage 2: harnesses/lib/decimal.R takes exact decimals from snprintf(),
# and decimal_parse needs ties and near-ties rounded correctly.
check(identical(c_snprintf("%.60e", 0.1), "1.000000000000000055511151231257827021181583404541015625000000e-01"), "%.60e of 0.1 is exact")
check(identical(c_strtod("1.00000000000000011102230246251565404236316680908203125"), 1), "strtod of the tie above 1 rounds to even")
check(identical(c_strtod("1.000000000000000111022302462515654042363166809082031250000001"), 1 + 2^-52), "strtod just above the tie above 1")
check(identical(c_strtod("0x1.000000000000081p0"), 1 + 2^-52), "strtod of hex digits past 53 bits")
# base-r-fuzz#20: macOS's strtod() aborts on this string (Apple Libc's
# strtofp.c, divideMPByMP), so c_strtod() never gives strtod() more than
# 26 significant digits. Just above a halfway point; padded zeros and a
# partial parse must not reach strtod() either.
abort_241 <- paste0(
  "8.742502065409320310132526336969440795710003427145462965015937",
  "06423657579722735873694689936307499846460891715336915016375574",
  "62923297114559979738989714163846474040290200237152056271923046",
  "00660971436454360627976711839437484741210937500000000001e-77"
)
check(identical(c_strtod(abort_241), 0x1.43f0a580dc5acp-253), "strtod of the 241-digit string macOS aborts on")
check(identical(c_strtod(sub("1e-77$", "0e-77", abort_241)), 0x1.43f0a580dc5acp-253), "strtod of the halfway point below it, to even")
check(identical(c_strtod(paste0("-", abort_241)), -0x1.43f0a580dc5acp-253), "strtod of it negated")
check(is.na(c_strtod(paste0(abort_241, "x"))), "a partial parse of it is NA")
check(identical(c_strtod(paste0("9007199254740993.", strrep("0", 3000))), 2^53), "strtod of a short tie padded with zeros")
check(identical(c_strtod(paste0("0.", strrep("0", 400), "1e400")), 0.1), "strtod past leading zeros")
check(identical(c_strtod(paste0("1797693134862315807937289714053034150799", strrep("9", 269))), Inf), "strtod above the tie at DBL_MAX")
check(identical(c_strtod("1e-99999999999"), 0) && identical(c_strtod("-1e99999999999"), -Inf), "strtod of huge exponents")
check(inherits(try(c_snprintf("%s", 1), silent = TRUE), "try-error"), "a non-float format is refused")

cat("oracle self-test passed:", R.version.string, R.version$platform, "\n")
