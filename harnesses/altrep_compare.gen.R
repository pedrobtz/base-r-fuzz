# Inputs for altrep_compare: bytes that harnesses/lib/altrep_case.R
# decodes into a case (decode_case(bytes)).
#
# Every byte string decodes to some case, so uniform random bytes are
# enough. A case needs about 40 bytes; shorter inputs fall back to the
# first choice of each remaining decision.

sys.source(file.path("harnesses", "lib", "altrep_case.R"), envir = environment())

generate <- function(n) {
  lapply(seq_len(n), function(i) {
    as.raw(sample.int(256L, sample(c(16L, 48L, 64L, 128L), 1L), replace = TRUE) - 1L)
  })
}

# How the summary shows an input: the case as R code on one line. The
# bytes are in the artifact.
describe <- function(bytes) {
  shown <- tryCatch(paste(render_case(decode_case(bytes)), collapse = "; "), error = function(e) "?")
  shown <- gsub("[[:cntrl:]]", " ", gsub("\\s+", " ", shown))
  sprintf("%d bytes: %s", length(bytes), substr(shown, 1L, 160L))
}
