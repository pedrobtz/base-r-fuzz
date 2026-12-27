# Inputs for regex_perl.R: arbitrary bytes, which rx_decode()
# (harnesses/lib/regex.R) reads as a pattern, a replacement, subjects
# and their encodings. Short inputs end in zeros, which it reads as the
# simplest choices.

platform_inputs <- 300L

sys.source(file.path("harnesses", "lib", "regex.R"), envir = environment())

generate <- function(n) {
  lapply(seq_len(n), function(i) as.raw(sample.int(256L, sample(24:96, 1L), replace = TRUE) - 1L))
}

describe <- function(bytes) {
  tryCatch(rx_describe(rx_decode(bytes, "pcre")), error = function(e) paste0("0x", paste(format(bytes), collapse = "")))
}
