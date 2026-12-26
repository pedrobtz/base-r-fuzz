# Target: bitwAnd(), bitwOr(), bitwXor(), bitwNot(), bitwShiftL() and
# bitwShiftR(), on integers and on doubles.
#
# Oracle: plain arithmetic on the bits, as ?bitwAnd documents them:
#   - "Each element of an integer vector has 32 bits": the two's
#     complement bits of the int, computed here with %/% and %% on
#     doubles (harnesses/lib/int32.R);
#   - "numeric vectors are coerced to integer vectors": as as.integer()
#     does, truncating towards zero, NA outside the integer range;
#   - "Shifting is done assuming the values represent unsigned
#     integers", and n is a "non-negative integer vector of values up to
#     31"; "The output element is NA if an input is NA (after coercion)
#     or an invalid shift";
#   - "Pairwise operations can result in integer NA": a result whose
#     bits are INT_MIN's is NA_integer_.
#
# Input: 10 bytes. 1-4 and 5-8 two little-endian ints a and b (INT_MIN
# is NA); 9 the shift n (-4 to 35, or NA); 10 how a, b and n are passed:
# as integers, or as doubles, whole, with a fraction, or out of range.
#
# Every check runs on every input. The error has one line per failing
# check, "<function>: value: <input class>", and never the value.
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

# The bits of a, or NULL for NA.
unsigned_bits <- function(a) if (is.na(a)) NULL else bits_of(to_unsigned(a))

pairwise <- function(a, b, f) {
  if (is.na(a) || is.na(b)) {
    return(NA_integer_)
  }
  from_unsigned(value_of_bits(f(unsigned_bits(a), unsigned_bits(b))))
}

valid_shift <- function(n) !is.na(n) && n >= 0L && n <= 31L

shift_left <- function(a, n) {
  if (is.na(a) || !valid_shift(n)) {
    return(NA_integer_)
  }
  from_unsigned((to_unsigned(a) * 2^n) %% 2^32)
}

shift_right <- function(a, n) {
  if (is.na(a) || !valid_shift(n)) {
    return(NA_integer_)
  }
  from_unsigned(to_unsigned(a) %/% 2^n)
}

# What R is given for an int: the int itself, or a double. "fraction"
# adds a fraction towards zero's other side of the int, so truncation
# must bring it back; "out of range" replaces it by a double that is not
# an int at all. Returns the value passed and the int it stands for.
passed <- function(a, how, extra) {
  switch(how,
    int = list(arg = a, int = a),
    whole = list(arg = as.double(a), int = a),
    fraction = {
      if (is.na(a)) {
        list(arg = NaN, int = NA_integer_)
      } else {
        f <- (extra %% 255 + 1) / 256
        v <- as.double(a) + if (a > 0 || (a == 0 && extra %% 2 == 0)) f else -f
        list(arg = v, int = a)
      }
    },
    out = list(arg = c(2^31, -2^31, 2^32, -2^31 - 0.5, Inf, -Inf, NaN, 1e10)[[extra %% 8 + 1]], int = NA_integer_)
  )
}

hows <- c("int", "whole", "fraction", "out")

test_one_input <- function(data) {
  if (length(data) < 10L) {
    return(invisible())
  }
  a <- read_int32(data[1:4])
  b <- read_int32(data[5:8])
  nb <- as.integer(data[[9L]])
  n <- if (nb %% 41L == 40L) NA_integer_ else nb %% 41L - 4L
  mode <- as.integer(data[[10L]])
  how_a <- hows[[mode %% 4L + 1L]]
  how_b <- hows[[(mode %/% 4L) %% 4L + 1L]]
  n_double <- (mode %/% 16L) %% 2L == 1L
  extra <- mode %/% 32L

  pa <- passed(a, how_a, extra)
  pb <- passed(b, how_b, extra + 3L)
  pn <- if (n_double && !is.na(n)) n + (extra %% 4L) / 4 else n
  # The shift as R coerces it: a double is truncated.
  n <- if (is.na(pn)) NA_integer_ else as.integer(trunc(pn))
  ia <- pa$int
  ib <- pb$int

  quiet <- function(expr) suppressWarnings(expr)
  results <- list(
    bitwAnd = list(quiet(bitwAnd(pa$arg, pb$arg)), pairwise(ia, ib, function(x, y) x * y)),
    bitwOr = list(quiet(bitwOr(pa$arg, pb$arg)), pairwise(ia, ib, function(x, y) pmax(x, y))),
    bitwXor = list(quiet(bitwXor(pa$arg, pb$arg)), pairwise(ia, ib, function(x, y) (x + y) %% 2)),
    bitwNot = list(quiet(bitwNot(pa$arg)), pairwise(ia, ia, function(x, y) 1 - x)),
    bitwShiftL = list(quiet(bitwShiftL(pa$arg, pn)), shift_left(ia, n)),
    bitwShiftR = list(quiet(bitwShiftR(pa$arg, pn)), shift_right(ia, n))
  )
  failed <- character()
  for (f in names(results)) {
    r <- results[[f]]
    platform_output(f, r[[1L]], check = f, reference = r[[2L]], class = paste(how_a, "a,", how_b, "b"))
    if (!identical(r[[1L]], r[[2L]])) {
      cls <- if (f %in% c("bitwShiftL", "bitwShiftR")) {
        paste(how_a, "a,", if (valid_shift(n)) "n 0..31" else if (is.na(n)) "n NA" else "n out of range")
      } else if (f == "bitwNot") {
        paste(how_a, "a")
      } else {
        paste(how_a, "a,", how_b, "b")
      }
      failed <- c(failed, paste(f, "value", cls, sep = ": "))
    }
  }
  if (length(failed)) {
    stop(errorCondition(paste(failed, collapse = "\n"), class = "check_failure"))
  }
}

fuzz(platform_wrap(test_one_input), engine = "none")
