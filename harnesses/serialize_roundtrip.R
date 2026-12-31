# Target: serialize()/unserialize() and saveRDS()/readRDS() must give
# back the value they were given, in every framing:
#   - serialize() to a raw vector, versions 2 and 3, each as XDR binary,
#     native binary, ascii = TRUE and ascii = NA;
#   - the same to a connection, read back from a connection;
#   - saveRDS() to a file, versions 2 and 3, uncompressed and with gzip,
#     bzip2, xz and zstd (zstd only where this R supports it: ?saveRDS
#     says it "needs OS support").
#
# Oracles:
#   - value: the value read back is the same as the value written, by
#     compare() in harnesses/lib/r_value.R (identical() at its strictest,
#     environments by structure, encoding marks included);
#   - bytes: equivalent framings must write the same stream. serialize()
#     to a connection writes what serialize() to a raw vector returns, and
#     a saveRDS() file decompresses to serialize(xdr = TRUE) of the same
#     version (?readRDS: "objects serialized to a connection by serialize
#     can be read back by readRDS and conversely"). Serializing the value
#     read back gives the same stream again;
#   - agreement: versions 2 and 3, XDR and native, ASCII and binary each
#     read back the same value.
#
# Relaxed on purpose, and only there:
#   - ascii = TRUE writes doubles in decimal, and ?save says "decimal
#     ASCII saves may not restore double/complex values exactly, and what
#     value is restored may depend on the R platform". Finite doubles
#     there are compared to a relative 1e-15 (%.16g, R's ascii format, is
#     within half a unit in the 16th digit). Within that of DBL_MAX the
#     16-digit decimal is above DBL_MAX and reads back as Inf, which this
#     allows too. For the same reason a stream written with ascii = TRUE
#     is not expected to come back byte for byte when the value read back
#     is serialized again.
#   - Both ASCII forms (ascii = TRUE and NA) write a NaN as the word "NA"
#     or "NaN" (?save: ascii = NA "writes double/complex numbers as binary
#     fractions"; a NaN is not a number), so its payload bits are not
#     kept: NaN payloads compare as identical(single.NA = TRUE) does.
#
# Every check runs on every input. Each failing check gives one line,
# "<check>: <side>: <class>", where the side is write (serializing
# errored), read (reading back errored), value, bytes or agree, and the
# class names the kind of node that differs (or, for an error, the type
# of the value), never the value.
library(zufuzz)
# Stage 9: platform_output() and platform_wrap() (harnesses/lib/platform.R).
local({
  file_arg <- grep("^--file=", commandArgs(FALSE), value = TRUE)
  lib <- file.path(dirname(sub("^--file=", "", file_arg[1L])), "lib", "platform.R")
  if (!length(file_arg) || !file.exists(lib)) lib <- file.path("harnesses", "lib", "platform.R")
  sys.source(lib, envir = globalenv())
})


# The shared decoder and comparator, next to this file (Rscript runs the
# harness by path, from the repository root or elsewhere).
local({
  file_arg <- grep("^--file=", commandArgs(FALSE), value = TRUE)
  lib <- file.path(dirname(sub("^--file=", "", file_arg[1L])), "lib", "r_value.R")
  if (!file.exists(lib)) lib <- file.path("harnesses", "lib", "r_value.R")
  sys.source(lib, envir = globalenv())
})

serialize_framings <- list(
  "v2 xdr" = list(version = 2L, ascii = FALSE, xdr = TRUE),
  "v2 native" = list(version = 2L, ascii = FALSE, xdr = FALSE),
  "v2 ascii" = list(version = 2L, ascii = TRUE, xdr = TRUE),
  "v2 ascii=NA" = list(version = 2L, ascii = NA, xdr = TRUE),
  "v3 xdr" = list(version = 3L, ascii = FALSE, xdr = TRUE),
  "v3 native" = list(version = 3L, ascii = FALSE, xdr = FALSE),
  "v3 ascii" = list(version = 3L, ascii = TRUE, xdr = TRUE),
  "v3 ascii=NA" = list(version = 3L, ascii = NA, xdr = TRUE)
)

zstd_ok <- tryCatch(
  {
    saveRDS(1, f <- tempfile(), compress = "zstd")
    unlink(f)
    TRUE
  },
  error = function(e) FALSE
)
compressions <- c("none", "gzip", "bzip2", "xz", if (zstd_ok) "zstd")

opts_for <- function(framing) {
  opts <- strict_opts
  if (!isFALSE(framing$ascii)) {
    opts$single_na <- TRUE
  }
  if (isTRUE(framing$ascii)) {
    opts$double_tol <- 1e-15
  }
  opts
}

attempt <- function(expr) tryCatch(suppressWarnings(expr), error = function(e) structure(list(e), class = "failed"))
failed <- function(x) inherits(x, "failed")

to_raw <- function(x, f) serialize(x, NULL, ascii = f$ascii, xdr = f$xdr, version = f$version)

to_connection <- function(x, f) {
  con <- rawConnection(raw(0L), "wb")
  on.exit(close(con))
  serialize(x, con, ascii = f$ascii, xdr = f$xdr, version = f$version)
  rawConnectionValue(con)
}

from_connection <- function(bytes) {
  con <- rawConnection(bytes, "rb")
  on.exit(close(con))
  unserialize(con)
}

file_bytes <- function(path) {
  con <- gzfile(path, "rb")
  on.exit(close(con))
  out <- raw()
  repeat {
    chunk <- readBin(con, "raw", 65536L)
    if (!length(chunk)) break
    out <- c(out, chunk)
  }
  out
}

# A subnormal in an ascii = NA stream's own text, where has_subnormal()
# cannot see it (inside an environment): glibc's 0x0.<digits>p-1022 or
# another library's exponent below -1022.
subnormal_text <- function(stream) {
  if (!is.raw(stream)) {
    return(NULL)
  }
  text <- rawToChar(stream[stream != as.raw(0L)])
  if (grepl("0x0\\.[0-9a-f]*[1-9a-f]|p-10(2[3-9]|[3-7][0-9])\\b", text, useBytes = TRUE)) {
    "?sprintf: %a of a subnormal is very platform-dependent"
  }
}

# Whether a value holds a subnormal double anywhere: in a double or
# complex vector, a list element, an attribute or a language object.
# unclass() first: vapply() calls as.list() on an object, and
# as.list.Date() sets the class of every element, which for an environment
# changes the value under test itself.
has_subnormal <- function(x, depth = 0L) {
  if (depth > 20L) {
    return(FALSE)
  }
  sub <- function(v) any(is.finite(v) & v != 0 & abs(v) < .Machine$double.xmin)
  found <- switch(typeof(x),
    double = sub(x),
    complex = sub(Re(x)) || sub(Im(x)),
    list = ,
    expression = any(vapply(unclass(x), has_subnormal, NA, depth = depth + 1L)),
    language = ,
    pairlist = any(vapply(as.list(unclass(x)), has_subnormal, NA, depth = depth + 1L)),
    closure = has_subnormal(formals(x), depth + 1L) || has_subnormal(body(x), depth + 1L),
    FALSE
  )
  found || (!is.null(attributes(x)) && typeof(x) != "environment" &&
    any(vapply(attributes(x), has_subnormal, NA, depth = depth + 1L)))
}

test_one_input <- function(data) {
  x <- decode_value(data, "serialize")
  class_x <- typeof(x)
  failures <- character()
  fail <- function(check, side, class) failures <<- c(failures, paste(check, side, class, sep = ": "))
  check_value <- function(check, y, opts) {
    if (failed(y)) {
      fail(check, "read", class_x)
    } else {
      d <- compare(x, y, opts)
      if (!is.null(d)) fail(check, "value", d)
    }
  }

  # Write every stream before comparing anything: comparing reads x, and
  # reading a deferred string expands it, which changes how x serializes.
  streams <- lapply(serialize_framings, function(f) attempt(to_raw(x, f)))
  # Stage 9: ascii = NA writes doubles with %a, and ?sprintf says "The
  # treatment of denormalized (aka 'subnormal') numbers is very
  # platform-dependent" (glibc writes 0x0.8p-1022 where others write
  # 0x1p-1023).
  sub_doc <- if (isTRUE(tryCatch(has_subnormal(x), error = function(e) FALSE))) "?sprintf: %a of a subnormal is very platform-dependent"
  for (name in names(streams)) {
    platform_output(paste("serialize", name), streams[[name]],
      check = paste("serialize", name), class = class_x,
      documented = if (grepl("ascii=NA", name, fixed = TRUE)) sub_doc %||% subnormal_text(streams[[name]])
    )
  }
  via_con <- lapply(serialize_framings, function(f) attempt(to_connection(x, f)))
  rds <- list()
  for (v in 2:3) {
    for (comp in compressions) {
      path <- tempfile(fileext = ".rds")
      compress <- if (comp == "none") FALSE else comp
      wrote <- attempt(saveRDS(x, path, version = v, compress = compress))
      rds[[sprintf("v%d %s", v, comp)]] <- list(
        version = v, path = path,
        bytes = if (failed(wrote)) wrote else attempt(file_bytes(path))
      )
    }
  }

  back <- list()
  for (name in names(serialize_framings)) {
    f <- serialize_framings[[name]]
    check <- paste("serialize", name)
    s <- streams[[name]]
    if (failed(s)) {
      fail(check, "write", class_x)
      next
    }
    y <- attempt(unserialize(s))
    back[[name]] <- y
    again <- if (failed(y)) NULL else attempt(to_raw(y, f))
    check_value(check, y, opts_for(f))
    if (!isTRUE(f$ascii) && !is.null(again) && (failed(again) || !identical(again, s))) {
      fail(paste(check, "reserialize"), "bytes", class_x)
    }

    con_check <- paste("serialize", name, "connection")
    s_con <- via_con[[name]]
    if (failed(s_con)) {
      fail(con_check, "write", class_x)
    } else {
      if (!identical(s_con, s)) fail(con_check, "bytes", class_x)
      check_value(con_check, attempt(from_connection(s_con)), opts_for(f))
    }
  }

  for (name in names(rds)) {
    r <- rds[[name]]
    check <- paste("saveRDS", name)
    if (failed(r$bytes)) {
      fail(check, "write", class_x)
      next
    }
    check_value(check, attempt(readRDS(r$path)), strict_opts)
    s <- streams[[sprintf("v%d xdr", r$version)]]
    if (!failed(s) && !identical(r$bytes, s)) fail(check, "bytes", class_x)
    unlink(r$path)
  }

  # Equivalent framings must agree with each other, which catches a value
  # that two framings both get wrong, but differently.
  agree <- function(check, a, b, opts) {
    ya <- back[[a]]
    yb <- back[[b]]
    if (is.null(ya) || is.null(yb) || failed(ya) || failed(yb)) {
      return()
    }
    d <- compare(ya, yb, opts)
    if (!is.null(d)) fail(check, "agree", d)
  }
  agree("v2 vs v3", "v2 xdr", "v3 xdr", strict_opts)
  agree("xdr vs native", "v3 xdr", "v3 native", strict_opts)
  agree("ascii=NA vs binary", "v3 ascii=NA", "v3 xdr", opts_for(serialize_framings[["v3 ascii=NA"]]))
  agree("ascii vs ascii=NA", "v3 ascii", "v3 ascii=NA", opts_for(serialize_framings[["v3 ascii"]]))

  if (length(failures)) {
    stop(errorCondition(paste(unique(failures), collapse = "\n"), class = "check_failure"))
  }
}

fuzz(platform_wrap(test_one_input), engine = "none")
