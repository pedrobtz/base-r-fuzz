# A proleptic Gregorian calendar, for the date and time harnesses.
#
# days_from_civil() and civil_from_days() are Howard Hinnant's algorithms
# from "chrono-Compatible Low-Level Date Algorithms"
# (https://howardhinnant.github.io/date_algorithms.html, public domain),
# written here in R with floor division on doubles. They count days from
# 1970-01-01, have a year 0 (1 BCE) and negative years, as ISO 8601 and
# ?Dates do, and are exact while every intermediate stays below 2^53,
# that is for years within about +-2.4e13. Nothing here calls R's date
# code: the harnesses check R against it.
#
# Sourced by harnesses and generators; see harnesses/lib/decimal.R.

# Floor division and its remainder, which is never negative.
fdiv <- function(a, b) floor(a / b)
fmod <- function(a, b) a - b * floor(a / b)

# Days since 1970-01-01 of year y, month m (1-12), day d (1-31).
days_from_civil <- function(y, m, d) {
  y <- y - (m <= 2)
  era <- fdiv(y, 400)
  yoe <- y - era * 400 # [0, 399]
  mp <- (m + 9) %% 12 # March is 0
  doy <- fdiv(153 * mp + 2, 5) + d - 1 # [0, 365]
  doe <- yoe * 365 + fdiv(yoe, 4) - fdiv(yoe, 100) + doy # [0, 146096]
  era * 146097 + doe - 719468
}

# The civil date of day z since 1970-01-01: list(y, m, d).
civil_from_days <- function(z) {
  z <- z + 719468
  era <- fdiv(z, 146097)
  doe <- z - era * 146097 # [0, 146096]
  yoe <- fdiv(doe - fdiv(doe, 1460) + fdiv(doe, 36524) - fdiv(doe, 146096), 365) # [0, 399]
  y <- yoe + era * 400
  doy <- doe - (365 * yoe + fdiv(yoe, 4) - fdiv(yoe, 100)) # [0, 365]
  mp <- fdiv(5 * doy + 2, 153) # [0, 11]
  d <- doy - fdiv(153 * mp + 2, 5) + 1 # [1, 31]
  m <- mp + ifelse(mp < 10, 3, -9) # [1, 12]
  list(y = y + (m <= 2), m = m, d = d)
}

is_leap <- function(y) (y %% 4 == 0 & y %% 100 != 0) | y %% 400 == 0

days_in_month <- function(y, m) {
  c(31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31)[m] + (m == 2 & is_leap(y))
}

# 0 is Sunday; 1970-01-01 was a Thursday.
weekday_from_days <- function(z) fmod(z + 4, 7)

# Everything strftime() and POSIXlt say about day z: the civil date,
# wday (0-6, Sunday 0), yday (0-365), %u (1-7, Monday 1), %U and %W
# (00-53, the first Sunday or Monday starting week 1), and the ISO 8601
# week %V (01-53) of week-based year %G: week 1 is the week, from Monday,
# that holds the year's first Thursday.
calendar_of_days <- function(z) {
  c0 <- civil_from_days(z)
  wday <- weekday_from_days(z)
  yday <- z - days_from_civil(c0$y, 1, 1)
  u <- ifelse(wday == 0, 7, wday)
  week_u <- fdiv(yday + 7 - wday, 7)
  week_w <- fdiv(yday + 7 - (u - 1), 7)
  # The Thursday of z's ISO week decides the week-based year.
  thursday <- z - (u - 1) + 3
  g <- civil_from_days(thursday)$y
  week_v <- fdiv(thursday - days_from_civil(g, 1, 1), 7) + 1
  list(
    y = c0$y, m = c0$m, d = c0$d, wday = wday, yday = yday, u = u,
    U = week_u, W = week_w, V = week_v, G = g
  )
}

# The civil fields of a time t in seconds since 1970-01-01 00:00 UTC,
# shifted by offset seconds: the calendar of its day, and hour, min and
# the whole seconds of the day; frac is t - floor(t), exact for |t| below
# 2^52.
civil_of_seconds <- function(t, offset = 0) {
  t <- t + offset
  whole <- floor(t)
  z <- fdiv(whole, 86400)
  s <- whole - z * 86400
  cal <- calendar_of_days(z)
  cal$hour <- fdiv(s, 3600)
  cal$min <- fdiv(s - cal$hour * 3600, 60)
  cal$sec <- s - cal$hour * 3600 - cal$min * 60
  cal$frac <- t - whole
  cal$days <- z
  cal
}

# The input class of a year: the bands where R's date code changes
# regime. POSIXct is a 32-bit time_t from 1902 to 2037 on old systems
# (?DateTimeClasses, "Valid ranges for times"), ?strptime reads years
# 0:9999 only, and R prints years before 1000 and after 9999 in ways
# ?strptime calls platform-dependent ("Printing years").
year_band <- function(y) {
  if (y < -9999) {
    "far past"
  } else if (y <= 0) {
    "BCE"
  } else if (y < 1000) {
    "0001-0999"
  } else if (y < 1900) {
    "1000-1899"
  } else if (y < 1970) {
    "1900-1969"
  } else if (y < 2038) {
    "1970-2037"
  } else if (y <= 9999) {
    "2038-9999"
  } else if (y < 1e6) {
    "10000-999999"
  } else {
    "far future"
  }
}

# The oracle's own check, run by every harness that sources this file
# before it fuzzes anything: published values, and a round trip and a
# step of one day over a range that crosses every leap rule.
civil_self_test <- function() {
  stopifnot(
    days_from_civil(1970, 1, 1) == 0,
    days_from_civil(2000, 3, 1) == 11017,
    days_from_civil(0, 3, 1) == -719468,
    days_from_civil(1, 1, 1) == -719162,
    days_from_civil(-1, 12, 31) == -719529,
    weekday_from_days(days_from_civil(2000, 1, 1)) == 6
  )
  # ISO 8601 examples: 2008-12-29 is 2009-W01-1, 2010-01-03 is
  # 2009-W53-7, 2005-01-01 is 2004-W53-6, 2008-01-01 is 2008-W01-2.
  iso <- function(y, m, d) {
    k <- calendar_of_days(days_from_civil(y, m, d))
    c(k$G, k$V, k$u)
  }
  stopifnot(
    identical(iso(2008, 12, 29), c(2009, 1, 1)),
    identical(iso(2010, 1, 3), c(2009, 53, 7)),
    identical(iso(2005, 1, 1), c(2004, 53, 6)),
    identical(iso(2008, 1, 1), c(2008, 1, 2))
  )
  z <- c(seq(-800000, -700000, by = 7), seq(-1000, 1000), seq(2900000, 3000000, by = 11))
  k <- civil_from_days(z)
  stopifnot(
    all(days_from_civil(k$y, k$m, k$d) == z),
    all(k$d >= 1 & k$d <= days_in_month(k$y, k$m))
  )
  nxt <- civil_from_days(z + 1)
  same_month <- nxt$y == k$y & nxt$m == k$m
  stopifnot(
    all(nxt$d[same_month] == k$d[same_month] + 1),
    all(nxt$d[!same_month] == 1 & k$d[!same_month] == days_in_month(k$y, k$m)[!same_month])
  )
  invisible(TRUE)
}
