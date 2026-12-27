# Stage 12: PCRE2 called directly (oracle/src/pcre.c). pattern and
# subject are raw vectors (their bytes, whatever R's encoding marks);
# offset is in bytes from 0. flags is the sum of pcre_flags' values.
pcre_flags <- c(
  utf = 1L, caseless = 2L, notbol = 4L, dfa = 8L, dotall = 16L,
  dollar_endonly = 32L, locale_tables = 64L, notempty_atstart = 128L,
  anchored = 256L, no_utf_check = 512L
)

# c(status, start0, end0, start1, end1, ...): status >= 1 on a match,
# -1 no match, -2 the pattern does not compile, -3 any other failure.
# Offsets are bytes from 0, -1 for an unset group.
pcre_match <- function(pattern, subject, offset = 0L, flags = 0L) {
  .Call(oracle_pcre_match, as.raw(pattern), as.raw(subject), as.integer(offset), as.integer(flags))
}

# list(error, capture_count, names).
pcre_info <- function(pattern, flags = 0L) {
  .Call(oracle_pcre_info, as.raw(pattern), as.integer(flags))
}

# PCRE2's version string, with attributes unicode and jit.
pcre_version <- function() .Call(oracle_pcre_version)

# The C library's towupper() (upper = TRUE) or towlower() of each code
# point, in the current locale.
c_wcase <- function(cps, upper = TRUE) .Call(oracle_wcase, as.integer(cps), as.logical(upper))
