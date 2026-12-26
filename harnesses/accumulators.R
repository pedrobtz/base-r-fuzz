# Target: the accumulators of sum(), mean(), cumsum(), prod() and
# stats::var() on double vectors, and of mean() and prod() on integer
# vectors, where long double is the suspected cause of platform
# differences: x86_64 (Linux, Windows) has the x87's 80-bit long double,
# macOS and Windows on arm64 have long double = double.
#
# Oracle: a model of each function in the oracle package
# (oracle/src/accumulate.c), run in this platform's long double and in
# double: one accumulator over the elements in order, converted to
# double by C's conversion, which rounds to nearest. mean() adds the
# mean of the residuals (two passes, as R does); var() takes the mean in
# two passes and sums the squared deviations, in long double. R must
# give the long double model's value. Where long double is double the
# two models are one.
#
# Documented, so left to the platform (each cited):
#   - the accumulator's width: ?sum, "Where possible extended-precision
#     accumulators are used, typically well supported with C99 and newer,
#     but possibly platform-dependent", and ?.Machine's Note, R "uses the
#     long double C type in quite a few places internally for
#     accumulators in e.g. sum". So x86_64 and arm64 may differ wherever
#     the long double model differs from the double one; R's output is
#     then marked documented for the platform comparison.
#   - NA against NaN: ?sum, "an NA or NaN value in any of the arguments
#     will cause a value of NA or NaN to be returned", and ?NA, which
#     leaves which one to the platform. Any NA or NaN matches any.
#   - var()'s products: where long double is double, a compiler may fuse
#     a product with its sum into one fused multiply-add (C11 6.5p8,
#     FP_CONTRACT), and clang does so by default, but not for every
#     element: on macOS arm64 (clang -O2) the unrolled loop adds its
#     products unfused and the remainder loop fuses them, so the last
#     n %% 4 are fused. Fused products for the last n %% 2, 4, 8 or 16
#     elements, or all of them, are accepted. This is C, not R.
# round() and signif() are in round_signif.R: their code has no long
# double.
#
# Input (harnesses/accumulators.gen.R): byte 1 the type (even double,
# odd integer), then the elements, little-endian.
#
# Every check runs on every input. Each failing check gives one line,
# "<function>: <how>: <class>": how is "not the long double model" or
# "error", and the class is the first of "integer", "NA, NaN or Inf"
# (an element), "beyond DBL_MAX" (the long double accumulator held a
# finite value past DBL_MAX), "large" (an element of 2^1000 or more),
# "subnormal" (an element) and "ordinary". Never the value.
library(zufuzz)
library(oracle)
# Stage 9: platform_output() and platform_wrap() (harnesses/lib/platform.R).
local({
  file_arg <- grep("^--file=", commandArgs(FALSE), value = TRUE)
  lib <- file.path(dirname(sub("^--file=", "", file_arg[1L])), "lib", "platform.R")
  if (!length(file_arg) || !file.exists(lib)) lib <- file.path("harnesses", "lib", "platform.R")
  sys.source(lib, envir = globalenv())
})

double_bits <- function(x) writeBin(as.double(x), raw(), size = 8L, endian = "big")

# Bit for bit, but any NA or NaN matches any NA or NaN (?sum, ?NA).
same_value <- function(a, b) {
  if (!identical(length(a), length(b)) || !is.double(a) || !is.double(b)) {
    return(FALSE)
  }
  na <- is.na(a)
  identical(na, is.na(b)) && identical(double_bits(a[!na]), double_bits(b[!na]))
}

decode <- function(data) {
  if (!length(data)) {
    return(NULL)
  }
  body <- data[-1L]
  if (as.integer(data[[1L]]) %% 2L == 1L) {
    readBin(body, "integer", length(body) %/% 4L, size = 4L, endian = "little")
  } else {
    readBin(body, "double", length(body) %/% 8L, size = 8L, endian = "little")
  }
}

input_class <- function(x, beyond) {
  if (is.integer(x)) {
    return("integer")
  }
  if (any(!is.finite(x))) {
    return("NA, NaN or Inf")
  }
  if (isTRUE(beyond > 0)) {
    return("beyond DBL_MAX")
  }
  if (any(abs(x) >= 2^1000)) {
    return("large")
  }
  if (any(x != 0 & abs(x) < .Machine$double.xmin)) {
    return("subnormal")
  }
  "ordinary"
}

test_one_input <- function(data) {
  x <- decode(data)
  if (is.null(x)) {
    return(invisible())
  }
  attempt <- function(expr) tryCatch(expr, error = function(e) structure(conditionMessage(e), class = "failed"))
  failed <- character()

  # One check: R's value against the long double model, or one of the
  # accepted alternatives. A model is c(value, beyond) or, for cumsum,
  # the partial sums then beyond.
  check <- function(label, got, wide, narrow, alternatives = list()) {
    take <- function(m) m[-length(m)]
    cls <- input_class(x, wide[[length(wide)]])
    models <- c(list(wide), alternatives)
    matched <- if (inherits(got, "failed")) list() else Filter(function(m) same_value(got, take(m)), models)
    ok <- length(matched) > 0L
    reference <- take(if (ok) matched[[1L]] else wide)
    platform_output(label, got,
      check = label, reference = reference, class = cls,
      documented = if (ok && !same_value(reference, take(narrow))) "?sum, ?.Machine: long double accumulators"
    )
    if (!ok) {
      failed <<- c(failed, paste(label, if (inherits(got, "failed")) "error" else "not the long double model", cls, sep = ": "))
    }
  }

  if (is.double(x)) {
    for (narm in c(FALSE, TRUE)) {
      label <- if (narm) "sum na.rm" else "sum"
      check(label, attempt(sum(x, na.rm = narm)), model_sum(x, narm), model_sum(x, narm, wide = FALSE))
      label <- if (narm) "prod na.rm" else "prod"
      check(label, attempt(prod(x, na.rm = narm)), model_prod(x, narm), model_prod(x, narm, wide = FALSE))
    }
    check("cumsum", attempt(cumsum(x)), model_cumsum(x), model_cumsum(x, wide = FALSE))
    check("mean", attempt(mean(x)), model_mean(x), model_mean(x, wide = FALSE))
    if (length(x) >= 2L) {
      n <- length(x)
      tails <- setdiff(unique(c(n %% c(2L, 4L, 8L, 16L), n)), 0L)
      check("var", attempt(stats::var(x)), model_var(x), model_var(x, wide = FALSE),
        alternatives = lapply(tails, function(t) model_var(x, tail = t))
      )
    }
  } else {
    check("mean", attempt(mean(x)), model_mean(x), model_mean(x, wide = FALSE))
    for (narm in c(FALSE, TRUE)) {
      label <- if (narm) "prod na.rm" else "prod"
      check(label, attempt(prod(x, na.rm = narm)), model_prod(x, narm), model_prod(x, narm, wide = FALSE))
    }
  }

  if (length(failed)) {
    stop(errorCondition(paste(failed, collapse = "\n"), class = "check_failure"))
  }
}

fuzz(platform_wrap(test_one_input), engine = "none")
