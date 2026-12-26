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

# A fresh, ordinary copy of an atomic vector: R's own vector, possibly
# ALTREP, is never serialized (R 4.6.2's wrapper of a wrapper fails
# after serialize(), rbugs-40).
platform_plain <- function(v) {
  out <- vector(typeof(v), length(v))
  if (length(v)) out[seq_along(v)] <- v
  out
}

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
    double = canon_double(platform_plain(x)),
    complex = {
      v <- platform_plain(x)
      complex(real = canon_double(Re(v)), imaginary = canon_double(Im(v)))
    },
    character = {
      v <- platform_plain(x)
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
    if (is.atomic(x)) platform_plain(x) else typeof(x)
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
    # A value R cannot read (rbugs-40 in R 4.6.2) is hashed as its error,
    # which is the same on every platform.
    error = function(e) charToRaw(paste("unhashable:", conditionMessage(e)))
  )
  if (length(bytes) > 14L) bytes <- bytes[-(1:14)]
  substr(digest::digest(bytes, "sha1", serialize = FALSE), 1L, 16L)
}

# A short text of a value, the same on every platform, for reading a
# difference: doubles as their 16 hex digits of bits (no C formatting),
# strings escaped as UTF-8, lists in brackets. At most 160 characters.
platform_show <- function(x, n = 160L) {
  bits <- function(v) {
    b <- writeBin(as.double(v), raw(), size = 8L, endian = "big")
    vapply(split(b, rep(seq_along(v), each = 8L)), function(r) paste(r, collapse = ""), "")
  }
  one <- function(x) {
    if (is.null(x)) {
      return("NULL")
    }
    v <- switch(typeof(x),
      double = paste0("d", ifelse(is.na(x), ifelse(is.nan(x), "NaN", "NA"), bits(x))),
      complex = paste0("c", bits(Re(x)), ",", bits(Im(x))),
      character = ifelse(is.na(x), "NA", paste0("\"", vapply(x, function(s) {
        r <- charToRaw(enc2utf8(s))
        paste(ifelse(r >= as.raw(0x20) & r < as.raw(0x7f) & r != as.raw(0x5c), rawToChar(r, multiple = TRUE), paste0("\\x", format(r))), collapse = "")
      }, ""), "\"")),
      integer = ,
      logical = ,
      raw = format(platform_plain(x)),
      list = ,
      expression = paste0("[", paste(vapply(as.list(x), one, ""), collapse = "; "), "]"),
      typeof(x)
    )
    paste(v, collapse = " ")
  }
  s <- tryCatch(one(x), error = function(e) paste("unshowable:", conditionMessage(e)))
  s <- gsub("[\t\n\r]", " ", s)
  if (nchar(s, "bytes") > n) paste0(substr(s, 1L, n), "...") else s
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
    class = field(class),
    shown = platform_show(value)
  )
  invisible()
}

# Stage 10: under a sanitized R, scripts/run.R sets BRF_SANITIZER_MARKS,
# and each input is framed on stderr by a line before it and a line after
# it (the second from on.exit(), so an R error still closes the frame).
# A sanitizer writes its report to the same stream, so the frame it falls
# in names the input. An input that opens a frame and never closes it is
# the one that ended the process. See scripts/sanitizer.R.
sanitizer_marks <- nzchar(Sys.getenv("BRF_SANITIZER_MARKS"))

sanitizer_mark <- function(data, what) {
  key <- digest::digest(data, "sha1", serialize = FALSE)
  cat(sprintf("\n@@brf-input %s %s@@\n", key, what), file = stderr())
}

platform_wrap <- function(f) {
  if (sanitizer_marks) {
    f <- platform_wrap_hashes(f)
    return(function(data) {
      sanitizer_mark(data, "start")
      on.exit(sanitizer_mark(data, "end"))
      f(data)
    })
  }
  platform_wrap_hashes(f)
}

platform_wrap_hashes <- function(f) {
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
