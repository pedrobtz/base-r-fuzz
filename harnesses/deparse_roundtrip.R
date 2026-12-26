# Target: deparse() and dput() with the options that promise a round
# trip, read back with parse() and dget(), must give back the value.
#
# ?.deparseOpts: control = "exact" (c("all", "hexNumeric")) "comes
# closest to making deparse() an inverse of parse() (but we have not yet
# seen an example where "all", now including "digits17", would not have
# been as good)". Both are checked, each through
#   - deparse(backtick = TRUE), at the default width.cutoff and, for
#     "exact", at 20 and 500 too, so line breaking is checked, then
#     parse(keep.source = FALSE) and eval();
#   - dput(), then dget().
#
# Oracles:
#   - value: the value read back is the same as the value deparsed, by
#     compare() in harnesses/lib/r_value.R;
#   - text: when the value came back exactly, deparsing it again gives
#     the same text; and dput() writes the lines deparse() returns.
#
# The values come from decode_value(bytes, "deparse"), which leaves out
# what deparse() cannot represent; harnesses/lib/r_value.R says what and
# cites the documentation. Relaxed on purpose, and only there:
#   - closures' environments: ?dput "If x is a function the associated
#     environment is stripped", and deparse() writes no environment;
#   - NaN payloads: R code has only the constants NA_real_ and NaN, so
#     text keeps no other payload (compared as identical(single.NA =
#     TRUE) does: "conceptually just one numeric NA and one NaN");
#   - complex numbers with a non-finite part: ?.deparseOpts, for both
#     "hexNumeric" and "digits17": "Complex numbers with one or both
#     non-finite components are output as if this option were not set",
#     that is with 15 significant digits. Their finite parts are compared
#     to a relative 1e-14;
#   - encoding marks: ?parse, strings "will have a declared encoding if
#     encoding is "latin1" or "UTF-8", or if text is supplied with every
#     element of known encoding in a Latin-1 or UTF-8 locale", so a latin1
#     mark cannot survive; identical() still compares the characters;
#   - attribute order: ?attributes, assigning attributes "sets any dim
#     attribute and then the remaining attributes in the order given", so
#     structure() moves dim first. Attributes compare as a set
#     (identical()'s default, attrib.as.set = TRUE), and the text check
#     is skipped when the order changed;
#   - formulas: ?.deparseOpts, "quoteExpressions": "Surround unevaluated
#     expressions, but not formulas, with quote()", so a call to `~`
#     evaluates to a formula when read back. It may come back with the
#     class "formula" and an ".Environment" attribute added.
# A deparse() that warns it cannot deparse the value ("warnIncomplete",
# part of "all": "a warning [is] issued if the deparser recognizes one of
# these situations") is documented as not round tripping, and that input
# is skipped.
#
# Doubles under "all" go through "%.17g" and R's parser, and under
# "exact" through "%a" and the parser. That is exact where R_strtod is
# correctly rounded; where it is not (pedrobtz/r-bugs#4: long double is
# double on macOS arm64 and Windows arm64) "all" fails on doubles, and
# "exact" on subnormals, which R_strtod's hex branch scales by 2^1074,
# out of range in a double.
#
# Every check runs on every input. Each failing check gives one line,
# "<check>: <side>: <class>", where the side is deparse (it errored),
# parse (parsing or evaluating the text errored), value or text. The
# class comes from localize() in harnesses/lib/r_value.R: the kind of the
# smallest part of the value that fails the same way on its own (a call
# by its syntax or a complex or subnormal constant in it, a double by its
# kind, an attribute by its name's kind), never the value.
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

deparse_opts <- modifyList(strict_opts, list(
  single_na = TRUE, complex_nonfinite_tol = 1e-14, closure_env = FALSE,
  encoding_marks = FALSE, formula = TRUE, attribute_order = FALSE
))

exact_opts <- modifyList(deparse_opts, list(complex_nonfinite_tol = 0, attribute_order = TRUE))

framings <- list(
  "deparse all" = list(control = "all", width = 60L),
  "deparse exact" = list(control = "exact", width = 60L),
  "deparse exact width=20" = list(control = "exact", width = 20L),
  "deparse exact width=500" = list(control = "exact", width = 500L),
  "dput all" = list(control = "all", dput = TRUE),
  "dput exact" = list(control = "exact", dput = TRUE)
)

# Deparsing, with a warning from "warnIncomplete" turned into a skip.
incomplete <- function(expr) {
  withCallingHandlers(expr, warning = function(w) {
    if (grepl("deparse may be incomplete|deparse of an S4 object|may not be source", conditionMessage(w))) {
      stop(errorCondition(conditionMessage(w), class = "deparse_incomplete"))
    }
    invokeRestart("muffleWarning")
  })
}

read_text <- function(text) {
  eval(parse(text = text, keep.source = FALSE)[[1L]], new.env(parent = baseenv()))
}

# deparse() is called with backtick = TRUE: ?deparse, "The default for the
# backtick option is not to quote single symbols but only composite
# expressions. This is a compromise to avoid breaking existing code."
# With the default, a lone symbol or one in a list deparses unquoted
# (quote(a b)). dput() always quotes them.
#
# For dput(), the text is the whole file, read as bytes: deparse() can
# write a raw carriage return inside backticks, which readLines() would
# take for a line end. path is where dput() wrote it.
to_text <- function(x, f, path = NULL) {
  if (isTRUE(f$dput)) {
    if (is.null(path)) {
      path <- tempfile()
      on.exit(unlink(path))
    }
    dput(x, path, control = f$control)
    readChar(path, file.size(path), useBytes = TRUE)
  } else {
    deparse(x, width.cutoff = f$width, backtick = TRUE, control = f$control)
  }
}

# The sides of one framing that fail for x: deparse (it errored), parse
# (parsing or evaluating the text errored), value (the value read back
# differs) or text (deparsing the value read back gives other text). NULL
# when deparse() says it cannot deparse x.
sides <- function(x, f) {
  path <- tempfile()
  on.exit(unlink(path))
  text <- tryCatch(incomplete(to_text(x, f, path)),
    deparse_incomplete = function(e) "skip",
    error = function(e) NULL
  )
  if (is.null(text)) {
    return("deparse")
  }
  if (identical(text, "skip")) {
    return(NULL)
  }
  y <- tryCatch(suppressWarnings(if (isTRUE(f$dput)) dget(path) else read_text(text)),
    error = function(e) structure(list(e), class = "failed")
  )
  if (inherits(y, "failed")) {
    return("parse")
  }
  # Text before value: comparing may expand a deferred string, which does
  # not change its text.
  # The text must come back only when the value did, exactly.
  again <- tryCatch(suppressWarnings(to_text(y, f)), error = function(e) NULL)
  c(
    if (!is.null(compare(x, y, deparse_opts))) "value",
    if (is.null(compare(x, y, exact_opts)) && !identical(enc2utf8(again), enc2utf8(text))) "text"
  )
}

# Stage 9: "exact" and "all" write doubles that do not round trip in
# decimal as %a, and ?sprintf says %a of a subnormal is very
# platform-dependent: glibc writes 0x0.<digits>p-1022, other libraries a
# normalised mantissa with an exponent below -1022.
hex_subnormal <- function(text) {
  if (!inherits(text, "failed") && any(grepl(
    "0x0\\.[0-9a-f]*[1-9a-f]+p-1022|0x1(\\.[0-9a-f]*)?p-10(2[3-9]|[3-7][0-9])",
    text, useBytes = TRUE
  ))) {
    "?sprintf: %a of a subnormal is very platform-dependent"
  }
}

# Whether a value holds a name or a symbol with a non-ASCII character:
# in names and other attributes, list elements, calls and closures.
non_ascii_names <- function(x, depth = 0L) {
  if (depth > 30L) {
    return(FALSE)
  }
  bad <- function(s) any(!is.na(s) & grepl("[^ -~]", s, useBytes = TRUE))
  here <- switch(typeof(x),
    symbol = bad(as.character(x)),
    language = ,
    pairlist = bad(names(x)) || any(vapply(as.list(x), function(e) {
      !missing(e) && non_ascii_names(e, depth + 1L)
    }, NA)),
    list = ,
    expression = any(vapply(x, non_ascii_names, NA, depth = depth + 1L)),
    closure = non_ascii_names(formals(x), depth + 1L) || non_ascii_names(body(x), depth + 1L),
    FALSE
  )
  here || bad(names(x)) ||
    (typeof(x) != "environment" && !is.null(attributes(x)) &&
      any(vapply(attributes(x), non_ascii_names, NA, depth = depth + 1L)))
}

test_one_input <- function(data) {
  x <- decode_value(data, "deparse")
  if (any(vapply(framings, function(f) {
    isTRUE(tryCatch(incomplete({
      to_text(x, f)
      FALSE
    }), deparse_incomplete = function(e) TRUE, error = function(e) FALSE))
  }, NA))) {
    return(invisible())
  }
  results <- lapply(framings, function(f) sides(x, f))
  # Stage 9: whether a non-ASCII name needs backquotes depends on which
  # characters count as letters: ?make.names, "The definition of a letter
  # depends on the current locale", with R's own tables on Windows and
  # macOS and the OS's on Linux.
  name_doc <- if (isTRUE(tryCatch(non_ascii_names(x), error = function(e) FALSE))) {
    "?make.names: which characters are letters depends on the locale and OS"
  }
  for (name in names(framings)) {
    # ?file: text-mode connections on Windows write CRLF, which dput()'s
    # file has; it is compared with LF.
    text <- tryCatch(
      gsub("\r\n", "\n", to_text(x, framings[[name]]), fixed = TRUE, useBytes = TRUE),
      error = function(e) structure(conditionMessage(e), class = "failed")
    )
    platform_output(name, text,
      check = c(name, paste(sub("^(dput|deparse) ", "dput ", name), "vs deparse")), class = typeof(x),
      documented = name_doc %||% hex_subnormal(text)
    )
  }
  failures <- character()
  for (name in names(framings)) {
    for (side in results[[name]]) {
      f <- framings[[name]]
      class <- localize(x, function(node) side %in% sides(node, f))
      failures <- c(failures, paste(name, side, class, sep = ": "))
    }
  }
  # dput() writes the lines deparse() returns at its default width.
  for (control in c("all", "exact")) {
    a <- tryCatch(to_text(x, framings[[paste("dput", control)]]), error = function(e) NULL)
    b <- tryCatch(to_text(x, framings[[paste("deparse", control)]]), error = function(e) NULL)
    if (is.null(a) || is.null(b)) {
      next
    }
    # Compared as bytes: dput() writes the file in the native encoding.
    # dput() writes through a text-mode connection. ?file: "For file-like
    # connections on Windows, translation of line endings (between LF and
    # CRLF) is done in text mode only", so its line ends are made LF first.
    if (.Platform$OS.type == "windows") {
      a <- gsub("\r\n", "\n", a, fixed = TRUE, useBytes = TRUE)
    }
    b <- paste0(paste(b, collapse = "\n"), "\n")
    Encoding(a) <- "bytes"
    Encoding(b) <- "bytes"
    if (!identical(a, b)) {
      failures <- c(failures, paste(paste("dput", control, "vs deparse"), "text", typeof(x), sep = ": "))
    }
  }

  if (length(failures)) {
    stop(errorCondition(paste(unique(failures), collapse = "\n"), class = "check_failure"))
  }
}

fuzz(platform_wrap(test_one_input), engine = "none")
