for (p in c("x*", "^", "$", "")) for (perl in c(FALSE, TRUE)) { g <- gregexpr(p, "", perl = perl)[[1]]; r <- regexpr(p, "", perl = perl); cat(sprintf("%-3s perl=%d gregexpr %d/%d regexpr %d/%d gsub %s regexec %d\n", p, perl, g, attr(g,"match.length"), r, attr(r,"match.length"), gsub(p, "-", "", perl = perl), regexec(p, "", perl = perl)[[1]][1])) }
g <- gregexpr("a", "", fixed = TRUE)[[1]]; print(g)
x <- c("", "a"); y <- x; regmatches(y, gregexpr("x*", x)) <- list("Z", c("Z","Q")); print(y)
