# Inputs for date_civil: 8 bytes, a little-endian double (days since
# 1970-01-01), and 4 bytes, a little-endian int32 step.
#
# Random bits are almost never a date, so most inputs are made from a
# civil date: a year from one of the classes in year_band(), weighted
# towards the edges where calendars go wrong (leap days, the turn of the
# year that decides ISO weeks, century years), sometimes with a
# fractional part, and sometimes a non-finite value or a raw double.
source(file.path("harnesses", "lib", "civil.R"), local = TRUE)

encode <- function(x, k) {
  c(writeBin(x, raw(), size = 8L, endian = "little"), writeBin(as.integer(k), raw(), size = 4L, endian = "little"))
}

random_k <- function() sample.int(.Machine$integer.max, 1L) * sample(c(-1L, 1L), 1L)

random_year <- function() {
  band <- sample(c("far past", "BCE", "early", "1000-1899", "1900-1969", "1970-2037", "2038-9999", "late", "far future", "edge"), 1L,
    prob = c(0.05, 0.08, 0.07, 0.1, 0.15, 0.2, 0.15, 0.07, 0.05, 0.08))
  switch(band,
    "far past" = -round(10^stats::runif(1L, 4, 9.3)),
    "BCE" = -sample.int(10000L, 1L) + 1,
    "early" = sample.int(999L, 1L),
    "1000-1899" = 999 + sample.int(901L, 1L),
    "1900-1969" = 1899 + sample.int(70L, 1L),
    "1970-2037" = 1969 + sample.int(68L, 1L),
    "2038-9999" = 2037 + sample.int(7962L, 1L),
    "late" = 9999 + sample.int(990000L, 1L),
    "far future" = round(10^stats::runif(1L, 6, 9.3)),
    # Around the documented limit of about 2.1 billion years.
    "edge" = sample(c(-1, 1), 1L) * (2147483647 - sample.int(200000000L, 1L) + 100000000)
  )
}

# Days of interest within a year: leap days, month ends and the first
# and last week, or any day.
random_day <- function(y) {
  pick <- sample(c("any", "feb", "turn", "month end"), 1L, prob = c(0.4, 0.2, 0.25, 0.15))
  switch(pick,
    any = days_from_civil(y, 1, 1) + sample.int(365L + is_leap(y), 1L) - 1,
    feb = days_from_civil(y, 2, 27) + sample.int(4L, 1L) - 1,
    turn = days_from_civil(y, 1, 1) + sample(-7:7, 1L),
    "month end" = {
      m <- sample.int(12L, 1L)
      days_from_civil(y, m, days_in_month(y, m))
    }
  )
}

century_year <- function() 100 * sample(-30:120, 1L) + sample(c(0, 0, 4, -4), 1L)

generate <- function(n) {
  lapply(seq_len(n), function(i) {
    kind <- sample(c("date", "century", "fraction", "special", "bits"), 1L,
      prob = c(0.6, 0.15, 0.15, 0.03, 0.07))
    switch(kind,
      date = encode(random_day(random_year()), random_k()),
      century = encode(random_day(century_year()), random_k()),
      fraction = {
        z <- random_day(random_year())
        f <- sample(c(stats::runif(1L), 0.5, 1e-9, 1 - 1e-9), 1L)
        encode(z + f, random_k())
      },
      special = encode(sample(c(NA, NaN, Inf, -Inf), 1L), random_k()),
      bits = c(as.raw(sample.int(256L, 8L, replace = TRUE) - 1L), encode(0, random_k())[9:12])
    )
  })
}

describe <- function(bytes) {
  if (length(bytes) < 8L) {
    return(paste0("0x", paste(format(bytes), collapse = "")))
  }
  x <- readBin(bytes[1:8], "double", size = 8L, endian = "little")
  k <- if (length(bytes) >= 12L) readBin(bytes[9:12], "integer", size = 4L, endian = "little") else NA
  if (!is.finite(x) || abs(x) > 2^53) {
    return(sprintf("%s days, k %d", oracle::c_snprintf("%.17g", x), k))
  }
  c0 <- civil_from_days(floor(x))
  sprintf("%s days (%.0f-%02.0f-%02.0f), k %d", oracle::c_snprintf("%.17g", x), c0$y, c0$m, c0$d, k)
}
