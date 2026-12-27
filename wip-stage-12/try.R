args <- commandArgs(TRUE)
dialect <- args[[1]]; engine <- args[[2]]; n <- as.integer(args[[3]]); seed <- as.integer(args[[4]])
source("harnesses/lib/platform.R"); source("harnesses/lib/regex.R")
set.seed(seed)
counts <- list(); first <- list()
for (i in seq_len(n)) {
  data <- as.raw(sample.int(256L, sample(24:96, 1L), replace = TRUE) - 1L)
  input <- tryCatch(rx_decode(data, dialect), error = function(e) {message("decode: ", conditionMessage(e)); NULL})
  if (is.null(input)) next
  for (ub in c(FALSE, TRUE)) {
    res <- tryCatch(rx_explain(input, ub, engine, list(case_overflow = TRUE), rx_run(input, ub, engine, list(case_overflow = TRUE))), error = function(e) list(list(fp = paste("ERROR", conditionMessage(e)), how = "err", class = "")))
    for (o in res) if (!is.null(o$how)) {
      k <- paste(o$fp, o$how, o$class, sep = ": ")
      counts[[k]] <- (counts[[k]] %||% 0) + 1
      if (is.null(first[[k]])) first[[k]] <- paste(rx_describe(input), "ub", ub, "\n      R:", paste(capture.output(dput(o$value)), collapse=""), "\n      want:", paste(capture.output(dput(o$reference)), collapse=""))
    }
  }
}
for (k in names(counts)) cat(counts[[k]], k, "\n   ", first[[k]], "\n")
