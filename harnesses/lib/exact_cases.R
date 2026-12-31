# The inputs of harnesses/exact_tests.R, decoded from bytes. The sizes
# keep every count of harnesses/lib/exact_counts.R below 2^53:
# choose(56, 28), 2^52 and 18! are.
exact_kinds <- c("wilcox", "signrank", "kendall", "spearman", "ansari", "ks", "fisher")
exact_sides <- c("two.sided", "less", "greater")

decode_case <- function(data) {
  if (length(data) < 4L) {
    return(NULL)
  }
  b <- as.integer(data)
  test <- exact_kinds[b[1L] %% length(exact_kinds) + 1L]
  rest <- b[-(1:4)]
  at <- function(i) {
    v <- rest[i]
    ifelse(is.na(v), 0L, v)
  }
  pair <- at(1L) * 256 + at(2L)
  # 1 to n, in order, reversed or centre first, then swapped by the
  # remaining bytes, two for each swap: few bytes leave an extreme order.
  arrange <- function(n) {
    p <- switch(at(1L) %% 3L + 1L, seq_len(n), rev(seq_len(n)), order(abs(seq_len(n) - (n + 1) / 2)))
    for (i in seq_len(min(length(rest) - 1L, 2L * n) %/% 2L)) {
      s <- at(c(2L * i, 2L * i + 1L)) %% n + 1L
      p[s] <- p[rev(s)]
    }
    as.double(p)
  }
  # byte 2's high bit counts k from the top of the support
  from_end <- function(top) if (b[2L] >= 128L) top - pair %% (top + 1) else pair %% (top + 1)
  case <- list(test = test, alternative = exact_sides[b[2L] %% 3L + 1L])
  m <- b[3L] %% 28L + 1L
  n <- b[4L] %% 28L + 1L
  c(case, switch(test,
    wilcox = list(m = m, n = n, k = from_end(m * n)),
    signrank = {
      n <- b[3L] %% 52L + 1L
      list(n = n, k = from_end(n * (n + 1) / 2))
    },
    kendall = ,
    spearman = {
      n <- b[3L] %% (if (test == "kendall") 17L else 8L) + 2L
      list(n = n, x = as.double(seq_len(n)), y = arrange(n))
    },
    ansari = {
      p <- arrange(m + n)
      list(m = m, n = n, x = p[seq_len(m)], y = p[-seq_len(m)])
    },
    ks = {
      # byte 4's high bit asks for ties: the ranks fall in groups
      p <- arrange(m + n)
      if (b[4L] >= 128L) p <- p %/% (at(1L) %/% 3L %% 5L + 2L)
      list(m = m, n = n, x = p[seq_len(m)], y = p[-seq_len(m)])
    },
    fisher = {
      nr <- b[3L] %% 3L + 2L
      nc <- b[4L] %% 3L + 2L
      cells <- at(seq_len(nr * nc)) %% (if (nr * nc == 4L) 14L else if (nr * nc <= 6L) 6L else 4L)
      x <- matrix(as.double(cells), nr, nc)
      # a row or column of zeros is dropped by fexact.c: ?fisher.test
      # wants at least 2 of each
      x <- x[rowSums(x) > 0, colSums(x) > 0, drop = FALSE]
      if (any(dim(x) < 2L) || sum(x) > 50) {
        return(NULL)
      }
      list(x = x)
    }
  ))
}
