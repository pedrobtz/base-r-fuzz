# Format doubles with the C runtime's snprintf()
#
# @param fmt One format holding a single floating-point conversion, such
#   as `"%.17g"`, and nothing else.
# @param x A double vector.
# @return A character vector, one element per element of `x`.
c_snprintf <- function(fmt, x) {
  pattern <- "^%[-+ #0]*[0-9]*(\\.[0-9]+)?[aAeEfFgG]$"
  if (!is.character(fmt) || length(fmt) != 1L || is.na(fmt) ||
    !grepl(pattern, fmt)) {
    stop("`fmt` must be one floating-point conversion such as \"%.17g\"")
  }
  .Call(oracle_snprintf, fmt, as.double(x))
}

# Parse strings with the C runtime's strtod()
#
# @param x A character vector.
# @return A double vector: `NA` where strtod() does not consume the whole
#   string. Out-of-range input gives what strtod() gives (`Inf` or 0).
c_strtod <- function(x) {
  .Call(oracle_strtod, as.character(x))
}
