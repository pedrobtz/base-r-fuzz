# Stage 9: the outputs of a harness, hashed per input, so that
# scripts/compare.R can compare the platforms of one CI run.
#
# A harness wraps its test_one_input() in platform_wrap() and calls
# platform_output() for each output it computes. Nothing is recorded
# unless BRF_PLATFORM_OUT names a file, which scripts/run.R sets only for
# the deterministic inputs (the corpus and a fixed-seed batch). Otherwise
# both are no-ops, and the arguments of platform_output() are never
# evaluated, so fuzzing pays nothing.
#
# platform_output(name, value, check, reference, documented, class):
#   - name: the output, unique within the input, such as "as.numeric";
#   - value: what R returned;
#   - check: the start of the fingerprint lines of the check that judges
#     this output (a line "<check>: ..." on this input means the check
#     failed here), or NULL when no check judges it;
#   - reference: the oracle's value for this output on this platform,
#     when it has one, such as the C runtime's snprintf(). A difference
#     between platforms that the reference shows too is explained by it;
#   - documented: why the harness accepted this output as a documented
#     platform difference, when it did, such as "?iconv";
#   - class: the input's class, for the comparison's fingerprint.
#
# Each output is written as one line: the input's sha1, the name, the
# hash of the value, the hash with NA and NaN merged, the hash of the
# reference, the check, the reason and the class. Values are hashed
# after canonicalisation:
#   - every NaN payload and sign becomes R's NaN, every NA R's NA, as
#     ?NA and ?NaN leave them to the platform ("Computations involving
#     NaN will return NaN or perhaps NA: which of those two is not
#     guaranteed and may depend on the R platform");
#   - strings become their UTF-8 bytes, without the encoding mark (all
#     platforms run in a UTF-8 locale, where "unknown" and "UTF-8" mean
#     the same, ?Encoding);
#   - environments, closures' environments and external pointers become
#     their type, since their addresses differ from run to run.
# The serialization (version 2, XDR, without its header, which holds
# the R version) is then hashed with SHA-1.

platform_out <- Sys.getenv("BRF_PLATFORM_OUT")
platform_state <- new.env()
platform_state$rows <- NULL

platform_canon <- function(x, merge_na = FALSE) {
  canon_double <- function(v) {
    nan <- is.nan(v)
    na <- is.na(v) & !nan
    if (merge_na) {
      v[nan | na] <- NA_real_
    } else {
      v[nan] <- NaN
      v[na] <- NA_real_
    }
    v
  }
  attrs <- attributes(x)
  out <- switch(typeof(x),
    double = canon_double(as.vector(x)),
    complex = {
      v <- as.vector(x)
      complex(real = canon_double(Re(v)), imaginary = canon_double(Im(v)))
    },
    character = {
      v <- as.vector(x)
      lapply(v, function(s) {
        if (is.na(s)) {
          return(NULL)
        }
        if (Encoding(s) == "latin1") s <- enc2utf8(s)
        charToRaw(s)
      })
    },
    list = lapply(unclass(x), platform_canon, merge_na = merge_na),
    expression = lapply(as.list(x), platform_canon, merge_na = merge_na),
    closure = list("closure", platform_canon(formals(x), merge_na), deparse(body(x))),
    environment = "environment",
    externalptr = "externalptr",
    weakref = "weakref",
    bytecode = "bytecode",
    symbol = list("symbol", platform_canon(as.character(x), merge_na)),
    language = list("language", lapply(as.list(x), platform_canon, merge_na = merge_na)),
    pairlist = list("pairlist", lapply(as.list(x), platform_canon, merge_na = merge_na)),
    if (is.atomic(x)) as.vector(x) else typeof(x)
  )
  # Attributes as two unnamed lists, their names and their values: a
  # named list's own attributes would otherwise recurse for ever.
  if (length(attrs) && typeof(x) %in% c("double", "complex", "character", "list", "expression", "integer", "logical", "raw")) {
    list(out, names(attrs), lapply(unname(attrs), platform_canon, merge_na = merge_na))
  } else if (length(attrs) && !is.null(attrs$names)) {
    list(out, platform_canon(attrs$names, merge_na))
  } else {
    out
  }
}

platform_hash <- function(x, merge_na = FALSE) {
  bytes <- tryCatch(
    serialize(platform_canon(x, merge_na), NULL, xdr = TRUE, version = 2L),
    error = function(e) stop("platform_hash: ", conditionMessage(e), call. = FALSE)
  )
  if (length(bytes) > 14L) bytes <- bytes[-(1:14)]
  substr(digest::digest(bytes, "sha1", serialize = FALSE), 1L, 16L)
}

platform_output <- function(name, value, check = NULL, reference = NULL, documented = NULL, class = "") {
  if (!nzchar(platform_out)) {
    return(invisible())
  }
  field <- function(x) gsub("[\t\n\r]", " ", paste(x, collapse = "|"))
  platform_state$rows[[length(platform_state$rows) + 1L]] <- c(
    name = field(name),
    hash = platform_hash(value),
    hash_na = platform_hash(value, merge_na = TRUE),
    reference = if (missing(reference)) "" else platform_hash(reference),
    check = field(check),
    documented = field(documented),
    class = field(class)
  )
  invisible()
}

platform_wrap <- function(f) {
  if (!nzchar(platform_out)) {
    return(f)
  }
  force(f)
  function(data) {
    platform_state$rows <- list()
    on.exit({
      rows <- platform_state$rows
      if (length(rows)) {
        key <- digest::digest(data, "sha1", serialize = FALSE)
        lines <- vapply(rows, function(r) paste(c(key, r), collapse = "\t"), "")
        cat(lines, file = platform_out, sep = "\n", append = TRUE)
      }
      platform_state$rows <- NULL
    })
    f(data)
  }
}
