# Inputs for compiler_eval: bytes that harnesses/lib/bc_program.R decodes
# into a program (decode_program(bytes)).
#
# Every byte string decodes to some program, so uniform random bytes are
# enough; their length sets how big the program can get.

sys.source(file.path("harnesses", "lib", "bc_program.R"), envir = environment())

generate <- function(n) {
  lapply(seq_len(n), function(i) {
    as.raw(sample.int(256L, sample(c(16L, 64L, 256L, 1024L), 1L), replace = TRUE) - 1L)
  })
}

# How the summary shows an input: the closure's body on one line. The
# bytes are in the artifact; deparse() shows -0 as 0.
describe <- function(bytes) {
  shown <- tryCatch(
    paste(deparse(body(render_closure(decode_program(bytes))), width.cutoff = 500L), collapse = " "),
    error = function(e) "?"
  )
  shown <- gsub("[[:cntrl:]]", " ", gsub("\\s+", " ", shown))
  sprintf("%d bytes: %s", length(bytes), substr(shown, 1L, 120L))
}
