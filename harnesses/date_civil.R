# Target: the Date class. as.Date(<numeric>), format() and strftime()'s
# fields, as.POSIXlt()'s fields, weekdays()/months()/quarters(),
# as.Date(<string>) with "%Y-%m-%d", "%Y/%m/%d" and "%Y-%j", the round
# trip through format(), and date arithmetic: + days, + difftime, -,
# and seq() by day, month and year.
#
# Input: 8 bytes, a little-endian double x (days since 1970-01-01), then
# 4 bytes, a little-endian int32 k (a step in days, months or years).
#
# Oracle: the proleptic Gregorian calendar of harnesses/lib/civil.R
# (Howard Hinnant's days_from_civil and civil_from_days), with year 0,
# and what the help pages say:
#   - ?Dates: dates "are always printed following the rules of the
#     current Gregorian calendar"; "When printing there is assumed to be
#     a year zero"; "Fractional days will be ignored when printing", so a
#     date is printed as the day floor(x) falls on; "When a date is
#     converted to a date-time (for example by as.POSIXct or as.POSIXlt
#     its time is taken as midnight in UTC"; dates "of more than about
#     780 billion days (2.1 billion years) from present" print as NA.
#   - ?strptime: the fields %j %U %W %u %V %G %w as defined there; "For
#     input, only years 0:9999 are accepted"; years before 1000 are
#     padded differently by platform and years before 1 CE "probably
#     not" printed correctly ("Printing years"), so a year outside
#     1000..9999 is compared as a number, its padding and the form of a
#     minus sign left alone.
#   - ?Ops.Date: a difftime added to a date is "rounded to the nearest
#     whole day"; a numeric is added as it is.
#   - ?seq.POSIXt (by "month"): "first advances the month without
#     changing the day: if this results in an invalid day of the month,
#     it is counted forward into the next month"; "year" likewise.
#
# Stage 9 (platforms compared, scripts/compare.R): format(), strftime()
# and "+ days" of a date whose year is outside 1000..9999 are marked
# documented: ?strptime, "Printing years": "For years 0 to 999 most OSes
# pad with zeros or spaces to 4 characters, but Linux/glibc outputs just
# the number", and years before 1 CE are probably not printed by OS
# facilities.
#
# Every check runs on every input. The error has one line per failing
# check, "<check>: <what>: <class>", never the value.
library(zufuzz)
years_documented <- "?strptime, Printing years: years 0 to 999 unpadded on Linux/glibc, before 1 CE not printed by OS facilities"
# Stage 9: platform_output() and platform_wrap() (harnesses/lib/platform.R).
local({
  file_arg <- grep("^--file=", commandArgs(FALSE), value = TRUE)
  lib <- file.path(dirname(sub("^--file=", "", file_arg[1L])), "lib", "platform.R")
  if (!length(file_arg) || !file.exists(lib)) lib <- file.path("harnesses", "lib", "platform.R")
  sys.source(lib, envir = globalenv())
})


local({
  file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
  lib <- file.path(if (length(file)) dirname(file[[1L]]) else "harnesses", "lib", "civil.R")
  if (!file.exists(lib)) lib <- file.path("harnesses", "lib", "civil.R")
  source(lib, local = globalenv())
})
civil_self_test()
invisible(Sys.setlocale("LC_TIME", "C"))

weekday_names <- c("Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday")
month_names <- c(
  "January", "February", "March", "April", "May", "June", "July",
  "August", "September", "October", "November", "December"
)

# ?Dates: beyond about 2.1 billion years from now, NA is documented.
printable <- function(y) abs(y) < 2.1e9

# The numbers in a formatted "<year><sep><mm><sep><dd>": NULL if the
# text is not of that form. The year may be padded with zeros or spaces
# and may carry a minus sign (?strptime, "Printing years").
read_ymd <- function(text, sep = "-") {
  if (is.na(text)) {
    return(NULL)
  }
  m <- regmatches(text, regexec(sprintf("^ *(-?) *([0-9]+)%s([0-9]{2})%s([0-9]{2})$", sep, sep), text))[[1L]]
  if (!length(m)) {
    return(NULL)
  }
  y <- as.numeric(m[[3L]])
  c(if (nzchar(m[[2L]])) -y else y, as.numeric(m[[4L]]), as.numeric(m[[5L]]))
}

iso_text <- function(y, m, d) sprintf("%04.0f-%02.0f-%02.0f", y, m, d)

# The format check: R's text for day z must read as the oracle's date,
# and be exactly "YYYY-MM-DD" for years 1000..9999.
check_format <- function(text, z) {
  k <- civil_from_days(z)
  got <- read_ymd(text)
  if (is.null(got)) {
    return("not a date")
  }
  if (!identical(got, c(k$y, k$m, k$d))) {
    return("wrong date")
  }
  if (k$y >= 1000 && k$y <= 9999 && !identical(text, iso_text(k$y, k$m, k$d))) {
    return("wrong text")
  }
  NULL
}

# Each strftime() field against the oracle, read as a number. %j is
# yday + 1. Returns the names of the fields that differ.
strftime_fields <- c("%j", "%U", "%W", "%u", "%V", "%G", "%w", "%d", "%m")
check_strftime <- function(d, z) {
  k <- calendar_of_days(z)
  want <- c(k$yday + 1, k$U, k$W, k$u, k$V, k$G, k$wday, k$d, k$m)
  text <- format(d, paste(strftime_fields, collapse = "|"))
  got <- suppressWarnings(as.numeric(gsub(" ", "", strsplit(text, "|", fixed = TRUE)[[1L]])))
  if (length(got) != length(want)) {
    return("all fields")
  }
  bad <- is.na(got) | got != want
  strftime_fields[bad]
}

check_lt <- function(lt, z) {
  k <- calendar_of_days(z)
  u <- unclass(lt)
  got <- c(
    u$year + 1900, u$mon + 1, u$mday, u$wday, u$yday,
    u$hour, u$min, u$sec
  )
  want <- c(k$y, k$m, k$d, k$wday, k$yday, 0, 0, 0)
  names(want) <- c("year", "mon", "mday", "wday", "yday", "hour", "min", "sec")
  names(want)[is.na(got) | got != want]
}

test_one_input <- function(data) {
  if (length(data) < 8L) {
    return(invisible())
  }
  x <- readBin(data[1:8], "double", size = 8L, endian = "little")
  k <- if (length(data) >= 12L) {
    readBin(data[9:12], "integer", size = 4L, endian = "little")
  } else {
    1L
  }
  if (is.na(k)) k <- 1L
  failed <- character()
  fail <- function(...) failed <<- c(failed, paste(...))

  d <- as.Date(x)

  # Non-finite days: ?strptime's Details say format() treats them "
  # analogously to type double" (as for POSIXlt, which a Date becomes).
  if (!is.finite(x)) {
    want <- if (is.na(x) && !is.nan(x)) NA_character_ else format(x)
    platform_output("format", format(d), check = "format", reference = want)
    if (!identical(format(d), want)) fail("format: not as double")
    if (!identical(is.na(d), is.na(x))) fail("is.na")
    cls <- if (is.nan(x)) "NaN" else if (is.na(x)) "NA" else "Inf"
    if (length(failed)) {
      stop(errorCondition(paste(failed, cls, sep = ": ", collapse = "\n"), class = "check_failure"))
    }
    return(invisible())
  }

  z <- floor(x)
  cal <- calendar_of_days(z)
  cls <- year_band(cal$y)
  if (cal$m == 2 && cal$d == 29) cls <- paste(cls, "leap day")
  if (x != z) cls <- paste(cls, "fractional")

  if (!printable(cal$y)) {
    # Documented NA; nothing else is checked, but R must not fail.
    text <- tryCatch(format(d), error = function(e) "error")
    if (identical(text, "error")) fail("format: error")
  } else {
    text <- format(d)
    # Stage 9: years outside 1000..9999 print differently by platform.
    years_doc <- if (cal$y < 1000 || cal$y > 9999) years_documented
    platform_output("format", text, check = "format", class = cls, documented = years_doc)
    platform_output("as.character", as.character(d), check = "as.character", class = cls)
    platform_output("strftime", format(d, paste(strftime_fields, collapse = "|")), check = "strftime", class = cls, documented = years_doc)
    platform_output("as.POSIXlt", unclass(as.POSIXlt(d)), check = "as.POSIXlt", class = cls)
    platform_output("as.POSIXct", as.numeric(as.POSIXct(d)), check = "as.POSIXct", class = cls)
    platform_output("weekdays, months, quarters, julian",
      list(weekdays(d), months(d), quarters(d), as.numeric(julian(d))),
      check = c("weekdays", "months", "quarters", "julian"), class = cls
    )
    why <- check_format(text, z)
    if (length(why)) fail("format:", why)
    # as.character() builds its own text (?strptime: format() and
    # as.character() "differ on purpose"), and pads years before 1000
    # its own way, so it is read as a date, not compared with format().
    got <- read_ymd(as.character(d))
    if (is.null(got) || !identical(got, c(cal$y, cal$m, cal$d))) fail("as.character: wrong date")

    bad <- check_strftime(d, z)
    if (length(bad)) fail(sprintf("strftime %s: wrong", bad))

    lt <- as.POSIXlt(d)
    bad <- check_lt(lt, z)
    if (length(bad)) fail(sprintf("as.POSIXlt %s: wrong", bad))

    ct <- as.numeric(as.POSIXct(d))
    if (is.na(ct) || ct != z * 86400) fail("as.POSIXct: not midnight UTC")

    if (!identical(weekdays(d), weekday_names[cal$wday + 1])) fail("weekdays: wrong")
    if (!identical(months(d), month_names[cal$m])) fail("months: wrong")
    if (!identical(quarters(d), paste0("Q", (cal$m - 1) %/% 3 + 1))) fail("quarters: wrong")
    if (!identical(as.numeric(julian(d)), x)) fail("julian: wrong")

    # Parsing, where ?strptime reads the year.
    if (cal$y >= 0 && cal$y <= 9999) {
      iso <- iso_text(cal$y, cal$m, cal$d)
      p <- as.numeric(as.Date(iso))
      if (is.na(p) || p != z) fail("as.Date %Y-%m-%d: wrong")
      p <- as.numeric(as.Date(gsub("-", "/", iso, fixed = TRUE)))
      if (is.na(p) || p != z) fail("as.Date %Y/%m/%d: wrong")
      p <- as.numeric(as.Date(sprintf("%04.0f-%03.0f", cal$y, cal$yday + 1), format = "%Y-%j"))
      if (is.na(p) || p != z) fail("as.Date %Y-%j: wrong")
      p <- as.numeric(tryCatch(as.Date(text), error = function(e) NA))
      if (is.na(p) || p != z) fail("round trip: wrong")
    }
  }

  # Arithmetic, on printable dates only: ?Dates gives no meaning to the
  # rest, and x * 86400 (difftime() works in seconds) overflows near
  # DBL_MAX. The step is small enough that the result is printable
  # whenever the start is. Differences go through seconds, so they are
  # compared with a few ulps of the days involved.
  k <- k %% 2000001L - 1000000L
  if (printable(cal$y)) {
    e <- d + k
    ey <- civil_from_days(floor(x + k))$y
    platform_output("+ days", list(as.numeric(e), format(e)),
      check = "+ days", class = cls,
      documented = if (ey < 1000 || ey > 9999) years_documented
    )
    if (!identical(as.numeric(e), x + k)) fail("+ days: wrong value")
    if (printable(civil_from_days(floor(x + k))$y)) {
      why <- check_format(format(e), floor(x + k))
      if (length(why)) fail("+ days: format:", why)
    }
    tol <- 8 * .Machine$double.eps * max(abs(x), abs(x + k), 1)
    df <- e - d
    if (!inherits(df, "difftime") || !identical(units(df), "days") ||
        !isTRUE(abs(as.numeric(df) - ((x + k) - x)) <= tol)) {
      fail("- dates: wrong")
    }
    dt <- difftime(e, d, units = "weeks")
    if (!isTRUE(abs(as.numeric(dt) - ((x + k) - x) / 7) <= tol)) fail("difftime weeks: wrong")
    # A difftime in hours is rounded to whole days (?Ops.Date); at a tie
    # either neighbour is accepted.
    h <- k %% 97L - 48L
    got <- as.numeric(d + as.difftime(h, units = "hours"))
    want <- x + c(floor(h / 24 + 0.5), ceiling(h / 24 - 0.5))
    if (is.na(got) || !any(got == want)) fail("+ difftime hours: wrong")
  }

  if (x == z && printable(cal$y)) {
    s <- seq(d, by = "day", length.out = 3L)
    if (!identical(as.numeric(s), z + 0:2)) fail("seq by day: wrong")
    n <- k %% 25L - 12L
    if (abs(cal$y) < 1e6) {
      mm <- cal$m - 1 + n
      want <- days_from_civil(cal$y + fdiv(mm, 12), fmod(mm, 12) + 1, cal$d)
      got <- tryCatch(as.numeric(seq(d, by = sprintf("%d months", n), length.out = 2L))[2L],
        error = function(e) NA)
      if (n != 0 && (is.na(got) || got != want)) fail("seq by month: wrong")
      want <- days_from_civil(cal$y + n, cal$m, cal$d)
      got <- tryCatch(as.numeric(seq(d, by = sprintf("%d years", n), length.out = 2L))[2L],
        error = function(e) NA)
      if (n != 0 && (is.na(got) || got != want)) fail("seq by year: wrong")
    }
  }

  if (length(failed)) {
    stop(errorCondition(paste(failed, cls, sep = ": ", collapse = "\n"), class = "check_failure"))
  }
}

fuzz(platform_wrap(test_one_input), engine = "none")
