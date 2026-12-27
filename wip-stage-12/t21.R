f <- function(p, s) { r <- regexpr(p, s); q <- regexpr(p, s, perl = TRUE); cat(sprintf("%-12s %-5s tre %d/%d perl %d/%d\n", p, s, r, attr(r,"match.length"), q, attr(q,"match.length"))) }
f("(^)*x", "ax"); f("(^)?x", "ax"); f("(^|)x", "ax"); f("(|^)x", "ax"); f("($|)a", "ab"); f("^|$", "ab")
f("(^)*", "ab"); f("a(^)*b", "ab"); f("a(^|)b", "ab"); f("a($|)b", "ab"); f("x*|$", "ab"); f("(^|a)b", "ab")
