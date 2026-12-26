# Target: difftime(). Its units, units = "auto", `-` on date-times and
# dates, `units<-`, as.numeric(units =), adding a difftime to a
# date-time, and c() and sum() over mixed units.
#
# Input: two 8-byte little-endian doubles t1 and t2 (seconds since
# 1970-01-01 UTC), then two bytes choosing units u1 and u2.
#
# Oracle: plain arithmetic on the seconds, and ?difftime:
#   - difftime(time1, time2, units) is time1 - time2 in those units,
#     where "days" is "a period of 24 hours" and a week is 7 of them;
#   - units = "auto" picks "the largest possible (excluding "weeks") in
#     which all the absolute differences are greater than one". At a
#     difference of exactly one unit (60 s, 3600 s, 86400 s) either
#     neighbour is accepted, since R tests "at least one";
#   - "If the units are changed, the numerical value is scaled
#     accordingly"; c() and sum() of mixed units give seconds.
# A conversion multiplies by a ratio of unit lengths, so converted
# values are compared to a few ulps; values computed as R documents
# them (a difference, then one division) must be exact.
#
# Every check runs on every input. The error has one line per failing
# check, "<check>: <what>: <class>", never the value.
library(zufuzz)
# Stage 9: platform_output() and platform_wrap() (harnesses/lib/platform.R).
local({
  file_arg <- grep("^--file=", commandArgs(FALSE), value = TRUE)
  lib <- file.path(dirname(sub("^--file=", "", file_arg[1L])), "lib", "platform.R")
  if (!length(file_arg) || !file.exists(lib)) lib <- file.path("harnesses", "lib", "platform.R")
  sys.source(lib, envir = globalenv())
})


units_all <- c("secs", "mins", "hours", "days", "weeks")
unit_secs <- c(secs = 1, mins = 60, hours = 3600, days = 86400, weeks = 604800)

near <- function(a, b, ulps = 4) {
  !is.na(a) && !is.na(b) && (a == b || abs(a - b) <= ulps * .Machine$double.eps * max(abs(a), abs(b)))
}

auto_units <- function(z) {
  a <- abs(z)
  if (!is.finite(a) || a < 60) {
    "secs"
  } else if (a < 3600) {
    "mins"
  } else if (a < 86400) {
    "hours"
  } else {
    "days"
  }
}

magnitude <- function(z) {
  a <- abs(z)
  if (is.nan(z)) {
    "NaN"
  } else if (is.na(z)) {
    "NA"
  } else if (is.infinite(z)) {
    "Inf"
  } else if (a == 0) {
    "zero"
  } else if (a < 1) {
    "under 1 s"
  } else if (a %in% c(60, 3600, 86400)) {
    "exactly one unit"
  } else if (a < 86400) {
    "under a day"
  } else if (a < 2^53) {
    "days"
  } else {
    "huge"
  }
}

test_one_input <- function(data) {
  if (length(data) < 16L) {
    return(invisible())
  }
  t1 <- readBin(data[1:8], "double", size = 8L, endian = "little")
  t2 <- readBin(data[9:16], "double", size = 8L, endian = "little")
  u1 <- units_all[[if (length(data) >= 17L) as.integer(data[[17L]]) %% 5L + 1L else 1L]]
  u2 <- units_all[[if (length(data) >= 18L) as.integer(data[[18L]]) %% 5L + 1L else 2L]]
  z <- t1 - t2
  cls <- magnitude(z)
  failed <- character()
  fail <- function(...) failed <<- c(failed, paste(...))

  c1 <- .POSIXct(t1, tz = "UTC")
  c2 <- .POSIXct(t2, tz = "UTC")

  d <- difftime(c1, c2, units = u1)
  platform_output("difftime", d, check = "difftime", reference = z / unit_secs[[u1]], class = cls)
  platform_output("difftime auto", difftime(c1, c2), check = "difftime auto", class = cls)
  want <- z / unit_secs[[u1]]
  if (!identical(units(d), u1) || !identical(as.numeric(d), want)) fail(sprintf("difftime %s: wrong", u1))

  auto <- difftime(c1, c2)
  ok_units <- auto_units(z)
  if (cls == "exactly one unit") {
    ok_units <- c(ok_units, units_all[[match(ok_units, units_all) - 1L]])
  }
  if (!units(auto) %in% ok_units) {
    fail("difftime auto: wrong units")
  } else if (!identical(as.numeric(auto), z / unit_secs[[units(auto)]])) {
    fail("difftime auto: wrong value")
  }
  minus <- c1 - c2
  if (!identical(units(minus), units(auto)) || !identical(as.numeric(minus), as.numeric(auto))) {
    fail("POSIXct - POSIXct: differs from difftime")
  }

  # Changing units scales the value.
  if (is.finite(z)) {
    d2 <- d
    units(d2) <- u2
    if (!identical(units(d2), u2) || !near(as.numeric(d2), z / unit_secs[[u2]])) fail("units<-: wrong")
    if (!near(as.numeric(d, units = u2), z / unit_secs[[u2]])) fail("as.numeric units: wrong")

    # A difftime added to a date-time is converted to seconds.
    back <- as.numeric(c2 + d)
    if (!near(back - t2, z, 8) && !near(back, t1, 8)) fail("POSIXct + difftime: wrong")

    # Mixed units: c() and sum() work in seconds.
    e <- as.difftime(as.numeric(d2), units = u2)
    both <- c(d, e)
    if (u1 != u2) {
      if (!identical(units(both), "secs") || !near(as.numeric(both)[1L], z) || !near(as.numeric(both)[2L], z)) {
        fail("c mixed units: wrong")
      }
      s <- sum(d, e)
      if (!identical(units(s), "secs") || !near(as.numeric(s), 2 * z)) fail("sum mixed units: wrong")
    }
  }

  # Dates: whole days, "computed as if in the UTC time zone".
  if (is.finite(t1) && is.finite(t2) && abs(t1) < 1e15 && abs(t2) < 1e15) {
    a <- floor(t1 / 86400)
    b <- floor(t2 / 86400)
    dd <- .Date(a) - .Date(b)
    if (!identical(units(dd), "days") || !identical(as.numeric(dd), a - b)) fail("Date - Date: wrong")
    dw <- difftime(.Date(a), .Date(b), units = "weeks")
    if (!near(as.numeric(dw), (a - b) / 7)) fail("difftime Date weeks: wrong")
  }

  if (length(failed)) {
    stop(errorCondition(paste(failed, cls, sep = ": ", collapse = "\n"), class = "check_failure"))
  }
}

fuzz(platform_wrap(test_one_input), engine = "none")
