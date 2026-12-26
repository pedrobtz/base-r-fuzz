# Target: POSIXct and POSIXlt in zones with daylight saving time:
# America/New_York, Europe/London, Australia/Lord_Howe (a 30-minute
# DST) and Pacific/Apia (which skipped 2011-12-30). as.POSIXlt()'s
# fields and gmtoff, as.POSIXct(<POSIXlt>), format() and
# as.POSIXct(<string>) back with and without a format (for one string
# and in a vector), and format()'s %z and %s, with the session
# in a third zone (Asia/Kolkata).
#
# Input: 8 bytes, a little-endian double t; 1 byte, the zone (mod 4); 1
# byte, the mode (even: t is an instant, seconds since 1970-01-01 UTC;
# odd: t is a local time, its civil fields read in the zone).
#
# Oracle. The time zone database differs by platform and version (Linux
# reads the system's, macOS and Windows R's own: ?timezones), so the
# offsets are not checked against a table. What is checked is that R
# agrees with itself and with the calendar of harnesses/lib/civil.R:
#   - ?DateTimeClasses: gmtoff is "The offset in seconds from GMT", set
#     on all current platforms, so the local fields of t are the UTC
#     fields of t + gmtoff.
#   - ?as.POSIXlt: "conversion from POSIXlt to POSIXct will validate
#     times in the selected time zone", and isdst "is needed to
#     distinguish times at the end of DST", so as.POSIXct(as.POSIXlt(t))
#     is t.
#   - A local time u is valid with offset o when as.POSIXlt(u - o)$gmtoff
#     is o. With the offsets in force within two days, a local time has
#     one such instant, two (ambiguous) or none (nonexistent). ?as.POSIXlt:
#     an ambiguous time "could be interpreted as either", so either
#     instant is accepted; for a nonexistent one "What happens in such
#     cases is OS-specific: one should expect the first to be NA", so NA
#     is accepted, or the local time read with either offset (the instant
#     just after the gap, as R gives since PR#18581).
#   - ?strptime: "%z Signed offset in hours and minutes from UTC"
#     (checked for whole-minute offsets: "Some platforms only recognize
#     hour or half-hour offsets for output", and an offset with seconds
#     has no exact form), and "%s (Output only.) The number of seconds
#     since the epoch".
#
# Stage 9 (platforms compared, scripts/compare.R): as.POSIXct() of a
# nonexistent or ambiguous local time is marked documented: ?as.POSIXlt,
# "What happens in such cases is OS-specific".
#
# Every check runs on every input. The error has one line per failing
# check, "<check>: <what>: <zone> <class>", never the value.
library(zufuzz)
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
Sys.setenv(TZ = "Asia/Kolkata")

zones <- c("America/New_York", "Europe/London", "Australia/Lord_Howe", "Pacific/Apia")
missing_zones <- setdiff(zones, OlsonNames())
if (length(missing_zones)) {
  stop("posixct_zones needs the zones ", paste(missing_zones, collapse = ", "))
}

band <- function(y) {
  if (y < 1900) "pre-1900" else if (y < 1970) "1900-1969" else if (y < 2038) "1970-2037" else "2038 on"
}

gmtoff_at <- function(u, zone) unclass(as.POSIXlt(.POSIXct(u, tz = zone)))$gmtoff
isdst_at <- function(u, zone) unclass(as.POSIXlt(.POSIXct(u, tz = zone)))$isdst

# The instants whose local time in zone is the local time l (seconds,
# as if UTC), from the offsets in force within two days of it.
instants_of <- function(l, zone) {
  probe <- l + c(-2, -1, -0.5, 0, 0.5, 1, 2) * 86400
  offsets <- unique(stats::na.omit(vapply(probe, gmtoff_at, 0, zone = zone)))
  cand <- l - offsets
  ok <- vapply(seq_along(cand), function(i) isTRUE(gmtoff_at(cand[[i]], zone) == offsets[[i]]), NA)
  list(valid = sort(unique(cand[ok])), all = sort(unique(cand)))
}

lt_fields <- function(lt) {
  u <- unclass(lt)
  c(u$year + 1900, u$mon + 1, u$mday, u$hour, u$min, floor(u$sec), u$wday, u$yday)
}
civil_fields <- function(k) c(k$y, k$m, k$d, k$hour, k$min, k$sec, k$wday, k$yday)
field_names <- c("year", "mon", "mday", "hour", "min", "sec", "wday", "yday")

local_text <- function(k) {
  sprintf("%04.0f-%02.0f-%02.0f %02.0f:%02.0f:%02.0f", k$y, k$m, k$d, k$hour, k$min, k$sec)
}

z_text <- function(off) {
  a <- abs(off)
  sprintf("%s%02d%02d", if (off < 0) "-" else "+", a %/% 3600, (a %% 3600) %/% 60)
}

test_one_input <- function(data) {
  if (length(data) < 8L) {
    return(invisible())
  }
  t <- readBin(data[1:8], "double", size = 8L, endian = "little")
  zone <- zones[[if (length(data) >= 9L) as.integer(data[[9L]]) %% 4L + 1L else 1L]]
  local_mode <- length(data) >= 10L && as.integer(data[[10L]]) %% 2L == 1L
  # Years 1800..2200 hold every transition; elsewhere the offset is
  # fixed or predicted (?DateTimeClasses, "Valid ranges for times").
  if (!is.finite(t) || abs(t) > 7e9) {
    return(invisible())
  }
  t <- floor(t)
  failed <- character()
  fail <- function(...) failed <<- c(failed, paste(...))
  s_wrong <- FALSE

  if (!local_mode) {
    ct <- .POSIXct(t, tz = zone)
    lt <- as.POSIXlt(ct)
    off <- unclass(lt)$gmtoff
    k <- civil_of_seconds(t, if (is.na(off)) 0 else off)
    cls <- paste(zone, band(k$y))
    platform_output("as.POSIXlt", unclass(lt), check = c("as.POSIXlt", "format %z"), class = cls)
    platform_output("format", format(ct, "%Y-%m-%d %H:%M:%S %z"), check = c("format", "format %z"), class = cls)
    if (is.na(off)) {
      fail("as.POSIXlt gmtoff: NA")
    } else {
      bad <- field_names[lt_fields(lt) != civil_fields(k)]
      if (anyNA(bad)) bad <- field_names
      if (length(bad)) fail(sprintf("as.POSIXlt %s: not UTC + gmtoff", bad))
      if (off %% 60 == 0 && !identical(format(ct, "%z"), z_text(off))) fail("format %z: wrong")
    }
    # isdst tells the two instants of an ambiguous local time apart
    # only when they differ in it. Where both have the same isdst (Apia
    # repeating 1892-07-04, London's double summer time and its British
    # Standard Time of 1968-71), either instant is accepted.
    back <- as.numeric(as.POSIXct(lt))
    same <- t
    if (!is.na(off)) {
      inst <- instants_of(t + off, zone)$valid
      same <- inst[vapply(inst, isdst_at, 0L, zone = zone) == unclass(lt)$isdst]
    }
    if (is.na(back) || !back %in% union(t, same)) fail("as.POSIXct(POSIXlt): wrong")
    # The class is the zone alone: the session's zone, not the input,
    # decides whether this holds.
    if (!identical(format(ct, "%s"), sprintf("%.0f", t))) s_wrong <- TRUE

    text <- format(ct, "%Y-%m-%d %H:%M:%S")
    if (!is.na(off)) {
      if (!identical(text, local_text(k))) fail("format: not the local fields")
      inst <- instants_of(t + off, zone)$valid
      back <- as.numeric(as.POSIXct(text, tz = zone, format = "%Y-%m-%d %H:%M:%S"))
      if (!t %in% inst) {
        fail("oracle: t is not an instant of its own local time")
      } else if (is.na(back) || !back %in% inst) {
        fail(if (length(inst) > 1L) "parse: ambiguous: neither instant" else "parse: wrong")
      }
    }
  } else {
    k <- civil_of_seconds(t)
    cls <- paste(zone, band(k$y))
    text <- local_text(k)
    if (k$y >= 1 && k$y <= 9999) {
      inst <- instants_of(t, zone)
      back <- as.numeric(as.POSIXct(text, tz = zone, format = "%Y-%m-%d %H:%M:%S"))
      kind <- if (!length(inst$valid)) "nonexistent" else if (length(inst$valid) > 1L) "ambiguous" else "unique"
      cls <- paste(cls, kind)
      # Stage 9: ?as.POSIXlt, "What happens in such cases is
      # OS-specific", for a nonexistent or an ambiguous local time.
      platform_output("as.POSIXct local", back,
        check = "as.POSIXct local", class = cls,
        documented = if (kind != "unique") "?as.POSIXlt: nonexistent and ambiguous local times are OS-specific"
      )
      ok <- switch(kind,
        nonexistent = is.na(back) || back %in% inst$all,
        ambiguous = !is.na(back) && back %in% inst$valid,
        unique = !is.na(back) && back == inst$valid
      )
      if (!ok) fail("as.POSIXct local: wrong")
      # Without format, as.POSIXct() tries ?as.POSIXlt's tryFormats in
      # turn. The text is in the first of them, so the result is the
      # same as with it, or for a nonexistent time NA or an error ("no
      # standard format works"); never another format's reading. And the
      # other elements of a vector keep their own times.
      dflt <- tryCatch(as.numeric(as.POSIXct(text, tz = zone)), error = function(e) NA)
      ok <- switch(kind,
        nonexistent = is.na(dflt) || dflt %in% inst$all,
        ambiguous = !is.na(dflt) && dflt %in% inst$valid,
        unique = !is.na(dflt) && dflt == inst$valid
      )
      if (!ok) fail("as.POSIXct local default formats: wrong")
      other <- "2000-06-15 12:34:56"
      pair <- tryCatch(as.POSIXct(c(text, other), tz = zone), error = function(e) NULL)
      if (!is.null(pair) && !identical(format(pair[2L], "%Y-%m-%d %H:%M:%S"), other)) {
        fail("as.POSIXct local default formats: other element changed")
      }
      # A valid result names a local time equal to the text, except in
      # a gap, where it is moved past it.
      if (!is.na(back) && kind != "nonexistent") {
        if (!identical(format(.POSIXct(back, tz = zone), "%Y-%m-%d %H:%M:%S"), text)) {
          fail("as.POSIXct local: format differs")
        }
      }
    }
  }

  lines <- c(
    if (length(failed)) paste(failed, cls, sep = ": "),
    if (s_wrong) paste0("format %s: wrong: ", zone, " from session Asia/Kolkata")
  )
  if (length(lines)) {
    stop(errorCondition(paste(lines, collapse = "\n"), class = "check_failure"))
  }
}

fuzz(platform_wrap(test_one_input), engine = "none")
