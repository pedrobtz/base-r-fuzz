# Exact null distributions for harnesses/exact_tests.R, by counting.
#
# Every count is a whole number below 2^53, so sums and products of
# counts are exact in doubles, and a probability, one count over
# another, is correctly rounded by its single division. No C code, no
# logs, and nothing shared with the algorithms in R's stats package.

exact_limit <- 2^53
exact_cache <- new.env()
memo <- function(key, expr) {
  if (is.null(exact_cache[[key]])) exact_cache[[key]] <- expr
  exact_cache[[key]]
}

# Subsets of size m of the scores by their sum: element s + 1 counts
# those that sum to s. With m NULL, subsets of every size.
subset_sums <- function(scores, m = NULL) {
  top <- sum(scores)
  if (is.null(m)) {
    f <- c(1, numeric(top))
    for (a in scores) f <- f + c(numeric(a), f)[seq_len(top + 1L)]
    return(f)
  }
  f <- matrix(0, m + 1L, top + 1L)
  f[1L, 1L] <- 1
  for (a in scores) {
    moved <- cbind(matrix(0, m + 1L, a), f)[, seq_len(top + 1L), drop = FALSE]
    f[-1L, ] <- f[-1L, , drop = FALSE] + moved[-(m + 1L), , drop = FALSE]
  }
  f[m + 1L, ]
}

# Mann-Whitney's U: the rank sum less its least value.
count_wilcox <- function(m, n) {
  memo(paste("wilcox", m, n), {
    f <- subset_sums(seq_len(m + n), m)
    f[seq.int(m * (m + 1) / 2 + 1, length.out = m * n + 1)]
  })
}
count_signrank <- function(n) memo(paste("signrank", n), subset_sums(seq_len(n)))
count_ansari <- function(m, n) {
  N <- m + n
  memo(paste("ansari", m, n), subset_sums(pmin(seq_len(N), N - seq_len(N) + 1), m))
}

# Permutations of n by concordant pairs: inserting the k-th element adds
# 0 to k - 1.
count_kendall <- function(n) {
  memo(paste("kendall", n), {
    f <- 1
    for (k in seq_len(n)) {
      g <- numeric(length(f) + k - 1L)
      for (j in seq_len(k)) {
        i <- seq_along(f) + j - 1L
        g[i] <- g[i] + f
      }
      f <- g
    }
    f
  })
}

# Permutations of n by sum((i - p(i))^2), over the subsets of images used.
count_spearman <- function(n) {
  memo(paste("spearman", n), {
    top <- (n^3 - n) / 3
    f <- matrix(0, 2^n, top + 1)
    f[1L, 1L] <- 1
    sizes <- vapply(seq_len(2^n) - 1L, function(s) sum(bitwAnd(s, 2^(0:(n - 1))) > 0), 0)
    for (s in which(sizes < n) - 1L) {
      i <- sizes[s + 1L] + 1
      for (j in seq_len(n)) {
        bit <- 2^(j - 1)
        if (bitwAnd(s, bit) > 0) next
        d <- (i - j)^2
        to <- s + bit + 1
        f[to, ] <- f[to, ] + c(numeric(d), f[s + 1L, ])[seq_len(top + 1)]
      }
    }
    f[2^n, ]
  })
}

# Kolmogorov-Smirnov: lattice paths from (0, 0) to (m, n) by whether the
# deviation i n - j m reaches q at a point where the pooled sample may be
# cut, that is, not inside a tie. Returns c(below q, at least q).
count_ks <- function(q, m, n, cut, side) {
  dev <- outer(0:m, 0:n, function(i, j) i * n - j * m)
  hit <- switch(side, two.sided = abs(dev), greater = dev, less = -dev) >= q
  hit <- hit & matrix(c(TRUE, cut)[outer(0:m, 0:n, `+`) + 1L], m + 1L)
  below <- matrix(0, m + 1L, n + 1L)
  for (i in 0:m) for (j in 0:n) {
    if (hit[i + 1L, j + 1L]) next
    below[i + 1L, j + 1L] <- if (i + j == 0) 1 else {
      (if (i > 0) below[i, j + 1L] else 0) + (if (j > 0) below[i + 1L, j] else 0)
    }
  }
  b <- below[m + 1L, n + 1L]
  c(b, whole_choose(m + n, m) - b)
}

# choose() by Pascal's rule, exact.
whole_choose <- function(n, k) {
  memo(paste("choose", n), {
    f <- 1
    for (i in seq_len(n)) f <- c(f, 0) + c(0, f)
    f
  })[k + 1]
}

# n! / prod(k!) as a product of binomials.
whole_multinomial <- function(k) {
  done <- 0
  w <- 1
  for (a in k) {
    done <- done + a
    w <- w * whole_choose(done, a)
  }
  w
}

# Tables with the margins of x, by weight: the number of ways to deal the
# observations gives each table prod over columns of a multinomial.
# Returns the weights, how many tables have each and x's own, or NULL
# past `most` states.
count_tables <- function(x, most = 20000) {
  splits <- function(total, room) {
    if (length(room) == 1L) {
      return(if (total <= room) matrix(total, 1L, 1L) else matrix(0, 0L, 1L))
    }
    do.call(rbind, lapply(0:min(total, room[1L]), function(a) {
      rest <- splits(total - a, room[-1L])
      if (nrow(rest)) cbind(rep(a, nrow(rest)), rest) else matrix(0, 0L, length(room))
    }))
  }
  states <- list(list(room = rowSums(x), w = 1, k = 1))
  for (total in colSums(x)) {
    pieces <- list()
    for (s in states) {
      ways <- splits(total, s$room)
      for (i in seq_len(nrow(ways))) {
        room <- s$room - ways[i, ]
        key <- paste(room, collapse = " ")
        pieces[[key]] <- c(pieces[[key]], list(list(room = room, w = s$w * whole_multinomial(ways[i, ]), k = s$k)))
      }
      if (sum(lengths(pieces)) > most) return(NULL)
    }
    states <- lapply(pieces, function(p) {
      w <- unlist(lapply(p, `[[`, "w"))
      k <- unlist(lapply(p, `[[`, "k"))
      u <- sort(unique(w))
      list(room = p[[1L]]$room, w = u, k = as.vector(rowsum(k, match(w, u))))
    })
    if (sum(vapply(states, function(s) length(s$w), 0L)) > most) return(NULL)
  }
  list(w = states[[1L]]$w, k = states[[1L]]$k, own = prod(apply(x, 2L, whole_multinomial)))
}
