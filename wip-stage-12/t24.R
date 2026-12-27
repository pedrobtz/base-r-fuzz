source("harnesses/lib/platform.R"); source("harnesses/lib/regex.R")
set.seed(8); n <- table(sapply(1:300, function(i) { data <- as.raw(sample.int(256L, sample(24:96, 1L), replace = TRUE) - 1L); input <- rx_decode(data, "ere"); r <- tryCatch(rx_run(input, FALSE, "tre"), error = function(e) {print(conditionMessage(e)); list()}); if (length(r) == 1) r[[1]]$fp else length(r) }))
print(n)
