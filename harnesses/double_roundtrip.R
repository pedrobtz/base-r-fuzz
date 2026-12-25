# Target: double -> text -> double must return the same bits.
# Oracle: with correctly rounded formatting and parsing, 17 significant digits
# always identify a double, so any difference is a finding. No compiled oracle
# is needed, but a finding does not say which side (format or parse) is wrong.
library(zufuzz)

same_double <- function(a, b) {
  identical(a, b) && identical(writeBin(a, raw()), writeBin(b, raw()))
}

test_one_input <- function(data) {
  if (length(data) < 8L) {
    return(invisible())
  }
  x <- readBin(data[1:8], "double", size = 8L, endian = "little")
  if (!is.finite(x)) {
    return(invisible())
  }
  failed <- c(
    if (!same_double(as.numeric(sprintf("%.17g", x)), x)) "sprintf %.17g",
    if (!same_double(as.numeric(format(x, digits = 17)), x)) "format digits=17"
  )
  # The message leaves x out on purpose: one fingerprint per failing check,
  # not one per value. The value is in the artifact's bytes.
  if (length(failed)) {
    stop("no round trip through ", paste(failed, collapse = " and "))
  }
}

fuzz(test_one_input, engine = "auto")
