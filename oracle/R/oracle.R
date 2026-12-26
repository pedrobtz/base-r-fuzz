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

# Models of R's accumulators (Stage 9), in this platform's long double
# (wide = TRUE) or in double (wide = FALSE). Each returns
# c(value, beyond), beyond being 1 when a long double accumulator went
# past DBL_MAX; model_cumsum() returns the partial sums, then beyond.
model_sum <- function(x, na.rm = FALSE, wide = TRUE) {
  .Call(oracle_model_sum, as.double(x), as.logical(na.rm), as.logical(wide))
}
model_prod <- function(x, na.rm = FALSE, wide = TRUE) {
  if (!is.integer(x)) x <- as.double(x)
  .Call(oracle_model_prod, x, as.logical(na.rm), as.logical(wide))
}
model_cumsum <- function(x, wide = TRUE) {
  .Call(oracle_model_cumsum, as.double(x), as.logical(wide))
}
model_mean <- function(x, wide = TRUE) {
  if (!is.integer(x)) x <- as.double(x)
  .Call(oracle_model_mean, x, as.logical(wide))
}
# model_var(): the products of the last 'tail' elements are fused
# multiply-adds, as a compiler may make them (FP_CONTRACT).
model_var <- function(x, wide = TRUE, tail = 0L) {
  .Call(oracle_model_var, as.double(x), as.logical(wide), as.integer(tail))
}
