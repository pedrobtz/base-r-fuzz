# Parse strings with the C runtime's strtol()
#
# @param x A character vector.
# @param base 0, or 2 to 36, as strtol() takes it.
# @return A double vector: `NA` where strtol() converts no digit, leaves
#   part of the string, or sets errno (overflow); otherwise the value,
#   which may lie outside R's integer range (long is 64 bits on Linux and
#   macOS, 32 on Windows).
c_strtol <- function(x, base) {
  base <- as.integer(base)
  if (length(base) != 1L || is.na(base) || !(base == 0L || (base >= 2L && base <= 36L))) {
    stop("`base` must be 0 or 2 to 36")
  }
  .Call(oracle_strtol, as.character(x), base)
}

# Format integers with the C runtime's snprintf()
#
# @param fmt One format holding a single integer conversion, such as
#   `"%+08d"` or `"%#x"`, and nothing else.
# @param x An integer vector. %o, %x and %X format its two's-complement
#   bits as unsigned int.
# @return A character vector, `NA` where `x` is `NA`.
c_snprintf_int <- function(fmt, x) {
  pattern <- "^%[-+ #0]*[0-9]*(\\.[0-9]+)?[dioxX]$"
  if (!is.character(fmt) || length(fmt) != 1L || is.na(fmt) ||
    !grepl(pattern, fmt)) {
    stop("`fmt` must be one integer conversion such as \"%5d\"")
  }
  if (!is.integer(x)) {
    stop("`x` must be an integer vector")
  }
  .Call(oracle_snprintf_int, fmt, x)
}
