# Inputs for exact_tests.R, decoded by harnesses/lib/exact_cases.R: the
# test, the alternative, two sizes and then the data. The number of data
# bytes varies, since few swaps leave the extreme orders, whose p-values
# are tiny. For wilcox and signrank, half of the statistics are drawn from
# the ends of the support.
sys.source(file.path("harnesses", "lib", "exact_cases.R"), envir = environment())

byte <- function(n = 1L, top = 255L) as.raw(sample.int(top + 1L, n, replace = TRUE) - 1L)

generate <- function(n) {
  lapply(seq_len(n), function(i) {
    kind <- sample.int(length(exact_kinds), 1L)
    head <- c(as.raw(kind - 1L), byte(3L))
    data <- if (kind <= 2L) {
      if (stats::runif(1L) < 0.5) c(as.raw(0L), byte(1L, 20L)) else byte(2L)
    } else if (exact_kinds[kind] == "fisher") {
      byte(16L)
    } else {
      byte(1L + 2L * sample(c(0L, 1L, 2L, 4L, 60L), 1L))
    }
    c(head, data)
  })
}

describe <- function(bytes) {
  case <- decode_case(bytes)
  if (is.null(case)) {
    return(paste0("0x", paste(format(bytes), collapse = "")))
  }
  show <- function(v) paste0("c(", paste(v, collapse = ", "), ")")
  switch(case$test,
    wilcox = sprintf("wilcox(k = %d, m = %d, n = %d)", as.integer(case$k), case$m, case$n),
    signrank = sprintf("signrank(k = %d, n = %d)", as.integer(case$k), case$n),
    fisher = sprintf("fisher %s: matrix(%s, %d)", case$alternative, show(case$x), nrow(case$x)),
    sprintf("%s %s: x = %s, y = %s", case$test, case$alternative, show(case$x), show(case$y))
  )
}
