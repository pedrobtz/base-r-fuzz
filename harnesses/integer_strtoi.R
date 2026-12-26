# Target: strtoi(x, base) for base 0 (the default, called with and
# without the argument) and every base from 2 to 36.
#
# Oracle: strtol() as the C standard specifies it (C17 7.22.1.4),
# written out below in plain arithmetic, and what ?strtoi says R makes
# of it:
#   - leading white space (isspace(): space, \t, \n, \v, \f, \r), an
#     optional sign, then digits of the base, with letters a-z or A-Z
#     for 10 to 35;
#   - base 16 may, and base 0 does, take a "0x" or "0X" prefix when a
#     hex digit follows it; base 0 reads a leading "0" as octal, and
#     everything else as decimal (?strtoi: "all other strings are
#     interpreted as base 10");
#   - ?strtoi: "Values which cannot be interpreted as integers or would
#     overflow are returned as NA_integer_": an empty string, no digits,
#     any character left over, and any value outside -(2^31 - 1) to
#     2^31 - 1 (-2^31 is NA_integer_ itself).
# The C runtime's own strtol() (oracle::c_strtol()) is the second
# referee: when R disagrees with the standard, the side is "strtol" if
# the C library gives what R gives, and "wrapper" if it does not.
#
# Input: byte 1 picks the base (0, 2 to 36, or the default); the rest is
# the string. Only ASCII strings are tested: isspace() of other bytes
# depends on the locale.
#
# Every check runs on every input. The error has one line per failing
# check, "<check>: <side>: <input class>", and never the value.
library(zufuzz)
library(oracle)
# Stage 9: platform_output() and platform_wrap() (harnesses/lib/platform.R).
local({
  file_arg <- grep("^--file=", commandArgs(FALSE), value = TRUE)
  lib <- file.path(dirname(sub("^--file=", "", file_arg[1L])), "lib", "platform.R")
  if (!length(file_arg) || !file.exists(lib)) lib <- file.path("harnesses", "lib", "platform.R")
  sys.source(lib, envir = globalenv())
})


local({
  file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
  lib <- file.path(if (length(file)) dirname(file[[1L]]) else "harnesses", "lib", "int32.R")
  if (!file.exists(lib)) lib <- file.path("harnesses", "lib", "int32.R")
  source(lib, local = globalenv())
})

white <- c(" ", "\t", "\n", "\v", "\f", "\r")

# The value of one character as a digit, NA if it is none.
digit_value <- function(ch) {
  match(tolower(ch), c(as.character(0:9), letters)) - 1L
}

# strtol() as C17 specifies it, then strtoi()'s rule: a list of the
# value (NA_integer_ when R must give NA) and the input's shape.
strtol_spec <- function(s, base) {
  ch <- strsplit(s, "", fixed = TRUE)[[1L]]
  n <- length(ch)
  at <- function(i) if (i <= n) ch[[i]] else ""
  i <- 1L
  while (i <= n && ch[[i]] %in% white) i <- i + 1L
  negative <- FALSE
  if (at(i) %in% c("+", "-")) {
    negative <- at(i) == "-"
    i <- i + 1L
  }
  b <- base
  hex_prefix <- at(i) == "0" && at(i + 1L) %in% c("x", "X") &&
    isTRUE(digit_value(at(i + 2L)) < 16L)
  if ((b == 0L || b == 16L) && hex_prefix) {
    b <- 16L
    i <- i + 2L
  } else if (b == 0L) {
    b <- if (at(i) == "0") 8L else 10L
  }
  start <- i
  v <- 0
  while (i <= n && isTRUE(digit_value(ch[[i]]) < b)) {
    # Past 2^33 the value is out of range whatever follows; stop
    # growing, so that it stays exact.
    v <- min(v * b + digit_value(ch[[i]]), 2^33)
    i <- i + 1L
  }
  if (i == start || i <= n) {
    return(list(value = NA_integer_, shape = "invalid"))
  }
  if (negative) v <- -v
  shape <- if (abs(v) > int_max + 1) {
    "overflow"
  } else if (abs(v) >= int_max) {
    "edge"
  } else {
    "valid"
  }
  list(value = int_result(v), shape = shape)
}

base_class <- function(base, default) {
  if (default) {
    return("default base")
  }
  if (base %in% c(0L, 2L, 8L, 10L, 16L, 36L)) {
    return(paste("base", base))
  }
  if (base < 10L) "base 3..9" else "base 11..35"
}

test_one_input <- function(data) {
  if (length(data) < 1L) {
    return(invisible())
  }
  sel <- as.integer(data[[1L]]) %% 38L
  default <- sel == 36L
  base <- if (sel == 0L || default) 0L else if (sel == 37L) 10L else sel + 1L
  bytes <- data[-1L]
  if (any(bytes == as.raw(0L)) || any(as.integer(bytes) > 0x7fL)) {
    return(invisible())
  }
  s <- rawToChar(bytes)

  spec <- strtol_spec(s, base)
  ours <- if (default) strtoi(s) else strtoi(s, base)
  libc <- c_strtol(s, base)
  libc <- if (is.na(libc)) NA_integer_ else int_result(libc)
  # The reference is the C library's strtol(), which strtoi() calls.
  platform_output("strtoi", ours, check = "strtoi", reference = libc, class = paste(base_class(base, default), spec$shape, sep = ", "))

  failed <- c(
    if (!identical(ours, spec$value)) {
      paste("strtoi", if (identical(ours, libc)) "strtol" else "wrapper", sep = ": ")
    },
    # Each element on its own: NA and "" are NA whatever their neighbours.
    if (!identical(
      if (default) strtoi(c(s, NA, "", s)) else strtoi(c(s, NA, "", s), base),
      c(ours, NA, NA, ours)
    )) {
      "strtoi vector: elements"
    }
  )
  if (length(failed)) {
    stop(errorCondition(
      paste(failed, paste(base_class(base, default), spec$shape, sep = ", "), sep = ": ", collapse = "\n"),
      class = "check_failure"
    ))
  }
}

fuzz(platform_wrap(test_one_input), engine = "none")
