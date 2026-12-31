# Target: the exact tests of stats and the distributions behind them:
#   - dwilcox(), pwilcox(), qwilcox(), dsignrank(), psignrank() and
#     qsignrank() (src/nmath/wilcox.c, signrank.c), both tails and scales;
#   - cor.test() with method "kendall" and "spearman" (kendall.c, prho.c),
#     ansari.test() (ansari.c), ks.test() and psmirnov() with and without
#     ties (ks.c), and fisher.test() on 2 x 2 and larger tables (fexact.c),
#     each with exact = TRUE where it has it.
#
# Oracle: counting (harnesses/lib/exact_counts.R). The sizes are kept
# where every count is a whole number below 2^53, so each reference is
# one count over another, correctly rounded.
#
# Tolerances, in ulps of the reference (on the log scale with
# |log p| < 1, of 1, as in harnesses/lib/maths.R):
#   - d: 16, plus 4 |log d| off the log scale, since dsignrank() is exp()
#     of a log (as in dist_tol(), harnesses/lib/maths.R); p of wilcox and signrank and every p-value but Fisher's:
#     16 plus one for each term of the sum, since they add rounded or
#     recursively computed terms;
#   - fisher.test(): a relative error of 1e-6. fexact.c merges path
#     lengths closer than 3.45254e-7 (its `tol`), and fisher.test() adds
#     tables within 1 + 1e-7 of the observed one (relErr), so tables whose
#     weights are that close to the observed one's but differ are skipped;
#   - quantiles: k with F(k - 1) < p <= F(k), p moved by the tolerance
#     of p either way.
#
# Documented, so not reported:
#   - ?cor.test: the Spearman p-values "are 'exact' for n < 10, and use an
#     Edgeworth series approximation for larger sample sizes": n is 2 to 9;
#   - ?fisher.test, ?ks.test: "exact" p-values with ties are conditional
#     on the observed margins or pooled sample, as counted here.
#
# Input (harnesses/exact_tests.gen.R): byte 1 the test, byte 2 the
# alternative (its high bit, for wilcox and signrank, counts k from the
# top), bytes 3 and 4 the sizes, the rest the data; missing bytes
# are 0.
#
# Each failing check gives one line, "<output>: <how>: <class>": how is
# as in harnesses/lib/maths.R, "below the quantile" or "above the
# quantile", and the class is "p below 1e-10" or "ordinary", with "ties"
# first when the sample has them.

library(zufuzz)

# Stage 9: platform_output() and platform_wrap() (harnesses/lib/platform.R);
# Stage 11: maths_call() and maths_report() (harnesses/lib/maths.R).
local({
  file_arg <- grep("^--file=", commandArgs(FALSE), value = TRUE)
  dir <- file.path(dirname(sub("^--file=", "", file_arg[1L])), "lib")
  if (!length(file_arg) || !file.exists(file.path(dir, "platform.R"))) dir <- file.path("harnesses", "lib")
  for (f in c("platform.R", "maths.R", "exact_counts.R", "exact_cases.R")) {
    sys.source(file.path(dir, f), envir = globalenv())
  }
})

judge <- function(out, r, ref, tol, class, fp = out, log = FALSE) {
  value <- if (r$failed) NA_real_ else as.numeric(r$value)
  err <- NA_real_
  how <- NULL
  if (r$failed) {
    how <- if (r$slow) "slow" else "error"
  } else if (length(value) != 1L || is.na(value)) {
    how <- "NaN"
  } else {
    unit <- maths_ulp(ref)
    if (log && abs(ref) < 1) unit <- maths_eps
    err <- if (identical(value, ref)) 0 else abs(value - ref) / unit
    if (is.na(err) || err > tol) how <- maths_how(value, ref)
  }
  list(out = out, fp = fp, value = r$value, reference = ref, err = err, tol = tol, how = how,
    class = class, documented = is.null(how) && !identical(value, ref))
}

p_class <- function(p, ties = FALSE) {
  paste0(if (ties) "ties, ", if (p < 1e-10) "p below 1e-10" else "ordinary")
}

# d, p and q at k of the distribution with these counts on 0, 1, ...
check_distribution <- function(name, counts, k, d, p, q) {
  total <- sum(counts)
  support <- seq_along(counts) - 1
  out <- list()
  add <- function(o) out[[length(out) + 1L]] <<- o
  mass <- counts[k + 1] / total
  for (lg in c(FALSE, TRUE)) {
    add(judge(paste0("d", name, if (lg) " log"), maths_call(d(k, lg)), if (lg) log(mass) else mass,
      16 + if (lg) 0 else 4 * abs(log(mass)),
      p_class(mass), paste0("d", name), lg))
  }
  low <- cumsum(counts)
  high <- total - low
  for (lower in c(TRUE, FALSE)) {
    side <- if (lower) "lower" else "upper"
    f <- (if (lower) low else high) / total
    tol <- 16 + length(counts)
    for (lg in c(FALSE, TRUE)) {
      label <- paste(side, if (lg) "log" else "")
      ref <- if (lg) log(f[k + 1]) else f[k + 1]
      add(judge(trimws(paste0("p", name, " ", label)), maths_call(p(k, lower, lg)), ref, tol,
        p_class(f[k + 1]), paste0("p", name, " ", side), lg))
      # the quantile at F(k) and halfway to its neighbour
      for (at in c("at F", "between")) {
        prob <- if (at == "at F") f[k + 1] else (f[k + 1] + (if (k > 0) f[k] else as.numeric(!lower))) / 2
        if (prob <= 0 || prob >= 1) next
        r <- maths_call(q(if (lg) log(prob) else prob, lower, lg))
        slack <- (tol + if (lg) 2 * max(1, abs(log(prob))) else 0) * maths_eps * prob
        ok <- if (lower) f >= prob - slack else f <= prob + slack
        least <- support[which(ok)[1L]]
        ok <- if (lower) f >= prob + slack else f <= prob - slack
        most <- if (any(ok)) support[which(ok)[1L]] else support[length(support)]
        v <- if (r$failed) NA_real_ else r$value
        how <- if (r$failed) "error" else if (is.na(v)) "NaN" else if (v < least) "below the quantile" else if (v > most) "above the quantile"
        add(list(out = trimws(paste0("q", name, " ", at, " ", label)), fp = paste0("q", name, " ", side), value = r$value,
          reference = if (least == most) least else NA_real_, how = how, class = p_class(prob), documented = FALSE))
      }
    }
  }
  out
}

# A p-value from the counts of a statistic on 0, 1, ...: up and down are
# the tails at s, and two.sided is twice the smaller, at most 1.
tail_p <- function(counts, s, tail) {
  at <- seq_along(counts) - 1
  down <- sum(counts[at <= s])
  up <- sum(counts[at >= s])
  switch(tail, down = down, up = up, two.sided = min(sum(counts), 2 * min(up, down))) / sum(counts)
}

test_one_input <- function(data) {
  case <- decode_case(data)
  if (is.null(case)) {
    return(invisible())
  }
  side <- case$alternative
  value_of <- function(call) {
    call <- substitute(call)
    env <- parent.frame()
    maths_call(eval(call, env)$p.value)
  }
  results <- switch(case$test,
    wilcox = check_distribution("wilcox", count_wilcox(case$m, case$n), case$k,
      function(x, lg) stats::dwilcox(x, case$m, case$n, lg),
      function(x, l, lg) stats::pwilcox(x, case$m, case$n, l, lg),
      function(p, l, lg) stats::qwilcox(p, case$m, case$n, l, lg)),
    signrank = check_distribution("signrank", count_signrank(case$n), case$k,
      function(x, lg) stats::dsignrank(x, case$n, lg),
      function(x, l, lg) stats::psignrank(x, case$n, l, lg),
      function(p, l, lg) stats::qsignrank(p, case$n, l, lg)),
    kendall = {
      counts <- count_kendall(case$n)
      s <- sum(outer(case$x, case$x, "<") & outer(case$y, case$y, "<"))
      ref <- tail_p(counts, s, switch(side, less = "down", greater = "up", side))
      r <- value_of(stats::cor.test(case$x, case$y, alternative = side, method = "kendall", exact = TRUE))
      list(judge(paste("kendall", side), r, ref, 16 + length(counts), p_class(ref)))
    },
    spearman = {
      counts <- count_spearman(case$n)
      s <- sum((case$x - case$y)^2)
      ref <- tail_p(counts, s, switch(side, less = "up", greater = "down", side))
      r <- value_of(stats::cor.test(case$x, case$y, alternative = side, method = "spearman", exact = TRUE))
      list(judge(paste("spearman", side), r, ref, 16 + length(counts), p_class(ref)))
    },
    ansari = {
      counts <- count_ansari(case$m, case$n)
      r <- rank(c(case$x, case$y))
      s <- sum(pmin(r, length(r) - r + 1)[seq_along(case$x)])
      ref <- tail_p(counts, s, switch(side, less = "up", greater = "down", side))
      r <- value_of(stats::ansari.test(case$x, case$y, alternative = side, exact = TRUE))
      list(judge(paste("ansari", side), r, ref, 16 + length(counts), p_class(ref)))
    },
    ks = {
      m <- case$m
      n <- case$n
      z <- sort(c(case$x, case$y))
      cut <- c(diff(z) != 0, TRUE)
      ties <- !all(cut)
      dev <- vapply(z[cut], function(v) sum(case$x <= v) * n - sum(case$y <= v) * m, 0)
      q <- max(0, switch(side, two.sided = abs(dev), greater = dev, less = -dev))
      paths <- count_ks(q, m, n, cut, side)
      ref <- paths / sum(paths)
      tol <- 16 + m + n
      r <- value_of(stats::ks.test(case$x, case$y, alternative = side, exact = TRUE))
      p <- function(lower) maths_call(stats::psmirnov(q / (m * n), c(m, n), if (ties) z, side, lower.tail = lower))
      list(
        judge(paste("ks", side), r, ref[2], tol, p_class(ref[2], ties)),
        judge(paste("psmirnov lower", side), p(TRUE), ref[1], tol, p_class(ref[1], ties)),
        judge(paste("psmirnov upper", side), p(FALSE), ref[2], tol, p_class(ref[2], ties))
      )
    },
    fisher = {
      x <- case$x
      two <- all(dim(x) == 2L)
      tables <- count_tables(x)
      if (is.null(tables)) {
        return(invisible())
      }
      close <- abs(tables$w / tables$own - 1)
      if (any(close > 0 & close < 1e-6)) {
        return(invisible())
      }
      if (two && side != "two.sided") {
        # the tables by their first cell, each with one weight
        a <- max(0, sum(x[1, ]) - sum(x[, 2])):min(sum(x[1, ]), sum(x[, 1]))
        w <- whole_choose(sum(x[, 1]), a) * whole_choose(sum(x[, 2]), sum(x[1, ]) - a)
        ref <- sum(w[if (side == "less") a <= x[1, 1] else a >= x[1, 1]]) / sum(w)
      } else {
        side <- "two.sided"
        ref <- sum((tables$w * tables$k)[tables$w <= tables$own]) / sum(tables$w * tables$k)
      }
      r <- value_of(stats::fisher.test(x, alternative = side, conf.int = FALSE))
      list(judge(paste("fisher", if (two) "2 x 2" else "r x c", side), r, ref, 1e-6 / maths_eps, p_class(ref)))
    }
  )
  maths_report(results)
}

fuzz(platform_wrap(test_one_input), engine = "none")
