# Inputs for serialize_roundtrip: bytes that harnesses/lib/r_value.R
# decodes into an R value (decode_value(bytes, "serialize")).
#
# Every byte string decodes to some value, so uniform random bytes are
# enough; their length sets how big the value can get.

sys.source(file.path("harnesses", "lib", "r_value.R"), envir = environment())

generate <- function(n) {
  lapply(seq_len(n), function(i) {
    as.raw(sample.int(256L, sample(c(8L, 32L, 128L, 512L), 1L), replace = TRUE) - 1L)
  })
}

# How the summary shows an input: the value's type and a short str() of
# it. The bytes are in the artifact.
describe <- function(bytes) {
  x <- tryCatch(decode_value(bytes, "serialize"), error = function(e) NULL)
  shown <- tryCatch(
    paste(trimws(utils::capture.output(utils::str(x, max.level = 2L, list.len = 3L, nchar.max = 40L))), collapse = " "),
    error = function(e) "?"
  )
  # One line, no tabs: the summary is a Markdown table and a TSV.
  shown <- gsub("[[:cntrl:]]", " ", substr(shown, 1L, 100L))
  sprintf("%d bytes: %s: %s", length(bytes), typeof(x), shown)
}
