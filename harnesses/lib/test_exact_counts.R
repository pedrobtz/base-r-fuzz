# Checks harnesses/lib/exact_counts.R against brute force on small cases.
# Usage: Rscript harnesses/lib/test_exact_counts.R
source(file.path("harnesses", "lib", "exact_counts.R"))

permutations <- function(n) {
  if (n == 1) {
    return(matrix(1))
  }
  p <- permutations(n - 1)
  do.call(rbind, lapply(seq_len(n), function(k) cbind(k, p + (p >= k))))
}
same <- function(a, b) stopifnot(isTRUE(all.equal(as.vector(a), as.vector(b), tolerance = 0)))

# Kendall and Spearman: all 720 orders of 6
p6 <- permutations(6)
same(count_spearman(6), tabulate(rowSums((p6 - col(p6))^2) + 1, 71))
concordant <- apply(p6, 1, function(p) sum(outer(1:6, 1:6, "<") & outer(p, p, "<")))
same(count_kendall(6), tabulate(concordant + 1, 16))

# Two samples of 4 and 5: all 126 splits
splits <- combn(9, 4)
same(count_wilcox(4, 5), tabulate(colSums(splits) - 9, 21))
scores <- pmin(1:9, 9:1)
same(count_ansari(4, 5), tabulate(colSums(matrix(scores[splits], 4)) + 1, sum(scores) + 1))
z <- c(1, 1, 2, 3, 3, 3, 4, 5, 5)
cut <- c(diff(z) != 0, TRUE)
deviations <- apply(splits, 2, function(i) {
  x <- seq_along(z) %in% i
  d <- (cumsum(x) * 5 - cumsum(!x) * 4)[cut]
  c(two.sided = max(abs(d)), greater = max(d, 0), less = max(-d, 0))
})
for (side in rownames(deviations)) {
  for (q in 1:20) {
    reached <- sum(deviations[side, ] >= q)
    same(count_ks(q, 4, 5, cut, side), c(126 - reached, reached))
  }
}

# Signed ranks of 8: all 256 sign patterns
signs <- as.matrix(expand.grid(rep(list(0:1), 8)))
same(count_signrank(8), tabulate(signs %*% 1:8 + 1, 37))

# A 2 x 3 table: all orders of the column labels against the rows
x <- matrix(c(2, 1, 0, 1, 2, 1), 2)
rows <- rep(1:2, rowSums(x))
labels <- unique(t(apply(permutations(7), 1, function(p) rep(1:3, colSums(x))[p])))
seen <- table(apply(labels, 1, function(h) paste(table(factor(rows, 1:2), factor(h, 1:3)), collapse = " ")))
tables <- count_tables(x)
stopifnot(sum(tables$k * tables$w) == 35, isTRUE(all.equal(sort(rep(tables$w, tables$k) / 35), sort(as.vector(seen) / 140))))

# The largest sizes the harness uses stay exact
stopifnot(
  whole_choose(56, 28) < 2^53, sum(count_wilcox(28, 28)) == whole_choose(56, 28),
  sum(count_ansari(28, 28)) == whole_choose(56, 28), sum(count_signrank(52)) == 2^52,
  factorial(18) < 2^53, sum(count_kendall(18)) == prod(as.double(1:18)), sum(count_spearman(9)) == 362880
)
cat("exact_counts.R agrees with brute force\n")
