# Inputs for posixct_utc: 8 bytes, a little-endian double (seconds since
# 1970-01-01 00:00 UTC), and 1 byte for the digits n.
#
# Most inputs are a civil date from date_civil's generator and a time of
# day, with a fractional second of one of the kinds that break
# formatting: none, a short decimal (0.29, 0.123), just below or above a
# whole second, or just below a whole minute. The rest are the instants
# around R's leap seconds (?DateTimeClasses), the 32-bit time_t limits,
# times just below 0, non-finite values and raw doubles.
sys.source(file.path("harnesses", "date_civil.gen.R"), envir = environment())

encode_t <- function(t) {
  c(writeBin(t, raw(), size = 8L, endian = "little"), as.raw(sample.int(256L, 1L) - 1L))
}

random_fraction <- function() {
  switch(sample(c("none", "decimal", "below", "above", "uniform"), 1L, prob = c(0.2, 0.3, 0.2, 0.1, 0.2)),
    none = 0,
    decimal = {
      digits <- sample.int(6L, 1L)
      sample.int(10L^digits, 1L) / 10^digits
    },
    below = 1 - 10^-stats::runif(1L, 6, 15),
    above = 10^-stats::runif(1L, 6, 15),
    uniform = stats::runif(1L)
  )
}

random_time <- function() {
  z <- random_day(random_year())
  sec <- switch(sample(c("any", "minute end", "day end", "midnight"), 1L, prob = c(0.5, 0.25, 0.15, 0.1)),
    any = sample.int(86400L, 1L) - 1,
    "minute end" = 60 * (sample.int(1440L, 1L) - 1) + 59,
    "day end" = 86399,
    midnight = 0
  )
  z * 86400 + sec + random_fraction()
}

generate <- function(n) {
  leaps <- as.numeric(.leap.seconds)
  lapply(seq_len(n), function(i) {
    kind <- sample(c("time", "leap", "time_t", "tiny", "special", "bits"), 1L,
      prob = c(0.8, 0.06, 0.04, 0.03, 0.02, 0.05))
    switch(kind,
      time = encode_t(random_time()),
      leap = encode_t(sample(leaps, 1L) + sample(c(-1, -1e-7, 0, 1e-7, 0.5, 1), 1L)),
      time_t = encode_t(sample(c(-1, 1), 1L) * 2^31 + sample(-2:1, 1L) + random_fraction()),
      tiny = encode_t(-10^-stats::runif(1L, 7, 300)),
      special = encode_t(sample(c(NA, NaN, Inf, -Inf), 1L)),
      bits = as.raw(sample.int(256L, 9L, replace = TRUE) - 1L)
    )
  })
}

describe <- function(bytes) {
  if (length(bytes) < 8L) {
    return(paste0("0x", paste(format(bytes), collapse = "")))
  }
  t <- readBin(bytes[1:8], "double", size = 8L, endian = "little")
  n <- if (length(bytes) >= 9L) as.integer(bytes[[9L]]) %% 7L else 6L
  if (!is.finite(t) || abs(t) > 2^52) {
    return(sprintf("%s s, n %d", oracle::c_snprintf("%.17g", t), n))
  }
  k <- civil_of_seconds(t)
  sprintf(
    "%s s (%.0f-%02.0f-%02.0f %02.0f:%02.0f:%02.0f), n %d", oracle::c_snprintf("%.17g", t),
    k$y, k$m, k$d, k$hour, k$min, k$sec, n
  )
}
