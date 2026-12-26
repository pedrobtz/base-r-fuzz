# Inputs for difftime_arith: t1 and t2 (8-byte little-endian doubles)
# and two unit bytes.
#
# t2 is a time from 1900 to 2100 or, less often, any double; t1 is t2
# plus a difference of a chosen size: zero, under a second, exactly one
# minute, hour or day (the edges of units = "auto"), up to a day, many
# days, or non-finite.
encode_d <- function(t1, t2) {
  c(
    writeBin(c(t1, t2), raw(), size = 8L, endian = "little"),
    as.raw(sample.int(256L, 2L, replace = TRUE) - 1L)
  )
}

random_difference <- function() {
  sgn <- sample(c(-1, 1), 1L)
  switch(sample(c("zero", "tiny", "edge", "day", "days", "huge", "special"), 1L,
    prob = c(0.05, 0.15, 0.2, 0.25, 0.25, 0.05, 0.05)),
    zero = 0,
    tiny = sgn * 10^stats::runif(1L, -9, 0),
    edge = sgn * (sample(c(60, 3600, 86400, 604800), 1L) + sample(c(0, 0, -1, 1, -1e-6, 1e-6), 1L)),
    day = sgn * stats::runif(1L, 0, 86400),
    days = sgn * round(stats::runif(1L, 0, 1e5)) * 86400 + sgn * sample(c(0, stats::runif(1L, 0, 86400)), 1L),
    huge = sgn * 10^stats::runif(1L, 10, 300),
    special = sample(c(NA, NaN, Inf, -Inf), 1L)
  )
}

generate <- function(n) {
  lapply(seq_len(n), function(i) {
    t2 <- if (stats::runif(1L) < 0.9) {
      stats::runif(1L, -2.2e9, 4.1e9)
    } else {
      readBin(as.raw(sample.int(256L, 8L, replace = TRUE) - 1L), "double", size = 8L, endian = "little")
    }
    encode_d(t2 + random_difference(), t2)
  })
}

describe <- function(bytes) {
  if (length(bytes) < 16L) {
    return(paste0("0x", paste(format(bytes), collapse = "")))
  }
  t <- readBin(bytes[1:16], "double", n = 2L, size = 8L, endian = "little")
  units <- c("secs", "mins", "hours", "days", "weeks")
  u <- if (length(bytes) >= 18L) units[as.integer(bytes[17:18]) %% 5L + 1L] else c("secs", "mins")
  sprintf(
    "t1 %s, t2 %s, %s then %s", oracle::c_snprintf("%.17g", t[[1L]]), oracle::c_snprintf("%.17g", t[[2L]]),
    u[[1L]], u[[2L]]
  )
}
