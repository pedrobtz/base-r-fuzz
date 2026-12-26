# Target: integer arithmetic and its overflow: +, -, *, %/%, %%, unary
# minus, abs(), sum() and cumsum() on integers.
#
# Oracle: exact arithmetic in doubles (harnesses/lib/int32.R) and what
# the help pages say:
#   - ?Arithmetic: for integer arguments the result is integer "(with
#     overflow, which occurs at +/- (2^31 - 1), returned as NA_integer_
#     with a warning)"; %/% is "floored" integer division, "q <- x %/% y
#     := floor(x/y)", and x %% y is x - y * (x %/% y), so "sign(r) ==
#     sign(y)"; "unless y == 0 where the result of %% is NA_integer_".
#     x %/% 0L is NA_integer_ too, as for %%, and neither warns.
#   - ?sum: "If all of the ... arguments are of type integer or
#     logical, then the sum is integer when possible and is double
#     otherwise. Integer overflow should no longer happen since R
#     version 3.5.0." So sum(a, b, c) is the exact sum, an integer when
#     it is in range (NA_integer_ for NA), a double when it is not, and
#     never warns. The class says when a running total, a + b, is out of
#     range though the sum is not.
#   - ?cumsum: "An NA value in x causes the corresponding and following
#     elements of the return value to be NA, as does integer overflow in
#     cumsum (with a warning)".
# NA in gives NA out, without a warning.
#
# The products of two ints can exceed 2^53, where a double is not
# exact; it is correctly rounded, so it is still in range exactly when
# the true product is, and exact when it is.
#
# Input: 12 bytes, three little-endian ints (INT_MIN is NA).
#
# Every check runs on every input. The error has one line per failing
# check, "<operation>: <value or warning>: <input class>", and never the
# value.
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
  lib <- file.path(if (length(file)) dirname(file[[1L]]) else "harnesses", "lib", "int32.R")
  if (!file.exists(lib)) lib <- file.path("harnesses", "lib", "int32.R")
  source(lib, local = globalenv())
})

with_warnings <- function(expr) {
  warnings <- character()
  value <- withCallingHandlers(expr, warning = function(w) {
    warnings <<- c(warnings, conditionMessage(w))
    invokeRestart("muffleWarning")
  })
  list(value = value, warned = length(warnings) > 0L)
}

# Expected value and whether it overflows, from exact values (NA in
# gives NA out, and no overflow).
exact <- function(v, inputs) {
  if (anyNA(inputs)) {
    return(list(value = NA_integer_, overflow = FALSE))
  }
  list(value = int_result(v), overflow = !is.na(v) && abs(v) > int_max)
}

floor_div <- function(x, y) {
  if (is.na(x) || is.na(y) || y == 0) NA_real_ else floor(as.double(x) / as.double(y))
}

# sum(): integer when possible, double otherwise, never a warning.
expected_sum <- function(v, inputs) {
  if (anyNA(inputs)) {
    return(list(value = NA_integer_, overflow = FALSE))
  }
  list(value = if (abs(v) > int_max) v else as.integer(v), overflow = FALSE)
}

expected_cumsum <- function(v) {
  out <- rep(NA_integer_, length(v))
  total <- 0
  overflow <- FALSE
  for (i in seq_along(v)) {
    if (is.na(v[[i]])) break
    total <- total + v[[i]]
    if (abs(total) > int_max) {
      overflow <- TRUE
      break
    }
    out[[i]] <- as.integer(total)
  }
  list(value = out, overflow = overflow)
}

# The class of the operation's operands and result.
op_class <- function(inputs, want) {
  if (anyNA(inputs)) {
    return("NA operand")
  }
  if (want$overflow) {
    return("overflow")
  }
  sizes <- vapply(inputs, function(v) {
    a <- abs(as.double(v))
    if (a >= 2^31 - 2^16) "near limit" else if (a >= 2^16) "large" else "small"
  }, "")
  paste(if ("near limit" %in% sizes) "near limit" else if ("large" %in% sizes) "large" else "small", "operands")
}

test_one_input <- function(data) {
  if (length(data) < 12L) {
    return(invisible())
  }
  a <- read_int32(data[1:4])
  b <- read_int32(data[5:8])
  c <- read_int32(data[9:12])
  da <- as.double(a)
  db <- as.double(b)
  dc <- as.double(c)
  q <- floor_div(a, b)

  cases <- list(
    "+" = list(with_warnings(a + b), exact(da + db, c(a, b)), c(a, b)),
    "-" = list(with_warnings(a - b), exact(da - db, c(a, b)), c(a, b)),
    "*" = list(with_warnings(a * b), exact(da * db, c(a, b)), c(a, b)),
    "%/%" = list(with_warnings(a %/% b), exact(q, c(a, b)), c(a, b)),
    "%%" = list(with_warnings(a %% b), exact(if (is.na(q)) NA_real_ else da - db * q, c(a, b)), c(a, b)),
    "unary -" = list(with_warnings(-a), exact(-da, a), a),
    "abs" = list(with_warnings(abs(a)), exact(abs(da), a), a),
    "sum" = list(with_warnings(sum(a, b, c)), expected_sum(da + db + dc, c(a, b, c)), c(a, b, c)),
    "sum of a vector" = list(with_warnings(sum(c(a, b, c))), expected_sum(da + db + dc, c(a, b, c)), c(a, b, c)),
    "cumsum" = list(with_warnings(cumsum(c(a, b, c))), expected_cumsum(c(da, db, dc)), c(a, b, c))
  )
  failed <- character()
  for (op in names(cases)) {
    got <- cases[[op]][[1L]]
    want <- cases[[op]][[2L]]
    platform_output(op, got, check = op, reference = list(value = want$value, warned = want$overflow), class = op_class(cases[[op]][[3L]], want))
    cls <- if (op %in% c("%/%", "%%") && !is.na(b) && b == 0L && !is.na(a)) "zero divisor" else op_class(cases[[op]][[3L]], want)
    if (op == "sum" && !is.na(a) && !is.na(b) && abs(da + db) > int_max) {
      cls <- paste0(cls, ", running total out of range")
    }
    failed <- c(
      failed,
      if (!identical(got$value, want$value)) paste(op, "value", cls, sep = ": "),
      if (got$warned != want$overflow) {
        paste(op, if (want$overflow) "warning missing" else "warning spurious", cls, sep = ": ")
      }
    )
  }
  if (length(failed)) {
    stop(errorCondition(paste(failed, collapse = "\n"), class = "check_failure"))
  }
}

fuzz(platform_wrap(test_one_input), engine = "none")
