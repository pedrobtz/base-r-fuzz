# Target: R's ALTREP classes (src/main/altclasses.c) and the code that
# takes their shortcuts: compact sequences (compact_intseq and
# compact_realseq, from from:to, seq_len(), seq_along(), seq.int() and
# seq() with a unit step), deferred string conversions (deferred_string,
# from as.character() of an integer or double vector without attributes)
# and wrappers (wrap_integer, wrap_real, ..., from sort(), which records
# sortedness and the absence of NA, and from attribute changes on a
# shared vector of 64 elements or more: structure(), names<-, dim<-,
# unname(), unclass(), as.vector(), attributes<-).
#
# Each input decodes into a case (harnesses/lib/altrep_case.R): a base
# vector, up to three steps on it, the scipen and OutDec options when it
# is made and when it is used, and the arguments of the checks. The case
# is built twice:
#   - through R's own classes, a new vector for every check, so that no
#     check sees what another did to it;
#   - as ordinary vectors: the base and the result of every step are
#     copied with readBin()/writeBin() or element by element into a
#     vector() (ar_materialise()), and as.character() converts at once,
#     through coerceVector()'s eager branch, which it takes when the
#     vector has an attribute. The harness stops with a plain error if a
#     copy is still ALTREP (.Internal(altrep_class())).
#
# Oracles:
#   - for a sequence base, arithmetic: from + step * (i - 1) in doubles,
#     bit for bit, and, for from:to, the type ?Colon documents ("of type
#     integer if from is integer-valued and the result is representable
#     in the integer type, otherwise of type "double"");
#   - for everything else, the ordinary copy. The vector itself and the
#     result of each check must be identical() at its strictest (bitwise
#     doubles, NA apart from NaN, attributes in order), with the same
#     warnings and errors; and the check must leave the vector as it was.
#
# The checks: sum, mean, range, min and max (with and without na.rm),
# sort and order (the case's decreasing, na.last and method; order also
# by sort.list), rev, [, [<- (the copy, the original after it, and
# is.unsorted, anyNA, sort, order, duplicated and sum of the copy, which
# must not keep the original's sortedness or NA flags), [[, is.na,
# anyNA, match both ways and %in%, unique, duplicated and anyDuplicated
# (both directions), which, cumsum, as.character, format, print, paste,
# identical() against the copy, serialize()/unserialize() over versions
# 2 and 3, XDR, native and hexadecimal ASCII (then is.unsorted, anyNA
# and an assignment on the result, and an assignment, a serialize() and
# a second assignment on a vector of its own), and is.unsorted (na.rm
# and strictly).
#
# Left out, as documented:
#   - sum() of a compact_realseq: its Sum method adds in closed form,
#     (n / 2) * (2 * from + step * (n - 1)), one rounding, while sum() of
#     an ordinary double vector accumulates, and ?sum says "Where
#     possible extended-precision accumulators are used, typically well
#     supported with C99 and newer, but possibly platform-dependent". The
#     ALTREP result is accepted when it is the correctly rounded exact sum
#     of the elements (exact_sum(), in two exact halves), as the ordinary
#     one would be with an exact accumulator.
#   - the type of seq.int() and seq(): ?seq, "seq.int and the default
#     method of seq for numeric arguments return a vector of type
#     "integer" or "double": programmers should not rely on which". Only
#     their values are checked against arithmetic; from:to's type is.
#   - whether a result is ALTREP: that is an implementation detail
#     (NEWS R 3.5.0, "the framework is still experimental"). Only values
#     are compared. So is losing a wrapper's metadata: code that asks for
#     a writable DATAPTR clears it (WRAPPER_WRAPPED_RW()), which is slower
#     but not wrong.
#   - the options a deferred conversion uses: those in force when
#     as.character() was called, not when the strings are first read
#     (NEWS R 3.6.0: "Deferred string conversions now record the OutDec
#     option setting when not equal to the default", and
#     R_deferred_coerceToString() records scipen the same way). The
#     reference converts at once, under the options of the build.
#   - the values of a sequence past 2^53, where not every integer is a
#     double: from + step * (i - 1) is rounded, and seq.int() derives
#     to, or by, from rounded sums (seq.int(2^53 - 4, length.out = 7)
#     steps by 4/3). That is arithmetic, not ALTREP; the ALTREP vector is
#     still compared with its ordinary copy there.
#   - sort(method = "quick") and order(method = "quick") are not
#     generated: ?sort, "ties may be reversed" by Quicksort, so the order
#     of tied elements is not promised.
#
# Every check runs on every input. Each failing check gives one line,
# "<check>[ (<arguments>)]: <aspect>: <kind>: <class>": the check, the
# arguments that select a different code path (na.last NA for sort and
# order, which removes NAs; the kind of index for [, [<- and [[), the
# aspect (value, warnings, error, original), the kind of difference
# (zero sign, NA vs NaN, length, type, ...) and the class of the vector:
# its ALTREP class, "(sorted)" for a wrapper whose sortedness is known,
# and what a wrapper wraps, from .Internal(inspect()), then one edge,
# the first of: with dim, past 2^53 or integer limits (an element within
# 600 of +-.Machine$integer.max or past it) for compact sequences, NA,
# "options changed" for strings converted under other options, empty,
# length 1, with attributes (other than the "a" that structure() sets).
# The direction of a sort, the no-NA flag and the other edges are left
# out: each split one bug into many fingerprints.
# Never the value. Two checks come before the others: "construct <base>:
# <kind>: <start class>" compares a sequence with arithmetic, and "step
# <step>: <aspect>: <kind>: <class>" reports the first step whose ALTREP
# result differs from the ordinary one, with the class of the vector the
# step was given; the checks are then skipped, since every one of them
# would see the same difference.
library(zufuzz)
# Stage 9: platform_output() and platform_wrap() (harnesses/lib/platform.R).
local({
  file_arg <- grep("^--file=", commandArgs(FALSE), value = TRUE)
  lib <- file.path(dirname(sub("^--file=", "", file_arg[1L])), "lib", "platform.R")
  if (!length(file_arg) || !file.exists(lib)) lib <- file.path("harnesses", "lib", "platform.R")
  sys.source(lib, envir = globalenv())
})


local({
  file_arg <- grep("^--file=", commandArgs(FALSE), value = TRUE)
  lib <- file.path(dirname(sub("^--file=", "", file_arg[1L])), "lib", "altrep_case.R")
  if (!file.exists(lib)) lib <- file.path("harnesses", "lib", "altrep_case.R")
  sys.source(lib, envir = globalenv())
})

# --- Comparing ----------------------------------------------------------

strict_identical <- function(a, b) {
  identical(a, b, num.eq = FALSE, single.NA = FALSE, attrib.as.set = FALSE, ignore.bytecode = FALSE, ignore.environment = FALSE, ignore.srcref = FALSE)
}

double_bits <- function(x) writeBin(x, raw(), size = 8L, endian = "big")
sign_bit <- function(x) as.integer(double_bits(x)[[1L]]) >= 128L

double_kinds <- function(a, b) {
  kinds <- character()
  for (i in seq_along(a)) {
    x <- a[[i]]
    y <- b[[i]]
    if (identical(double_bits(x), double_bits(y))) next
    kinds <- c(kinds, if (is.na(x) || is.na(y)) {
      if (!(is.na(x) && is.na(y))) {
        "NA"
      } else if (is.nan(x) != is.nan(y)) {
        "NA vs NaN"
      } else if (sign_bit(x) != sign_bit(y)) {
        "NaN sign"
      } else {
        "NaN payload"
      }
    } else if (x == 0 && y == 0) {
      "zero sign"
    } else {
      "value"
    })
  }
  unique(kinds)
}

# The kinds of difference between two values. character() when they are
# the same.
value_kinds <- function(a, b) {
  if (strict_identical(a, b)) {
    return(character())
  }
  if (!identical(typeof(a), typeof(b))) {
    return("type")
  }
  if (!is.atomic(a) && !is.list(a)) {
    return("other")
  }
  if (length(a) != length(b)) {
    return("length")
  }
  kinds <- character()
  aa <- attributes(a)
  ab <- attributes(b)
  if (!strict_identical(aa, ab)) {
    kinds <- c(kinds, if (!identical(names(aa), names(ab))) "attributes" else paste("attribute", names(aa)[!mapply(strict_identical, aa, ab)][[1L]]))
  }
  kinds <- c(kinds, switch(typeof(a),
    double = double_kinds(as.vector(a), as.vector(b)),
    complex = double_kinds(c(Re(a), Im(a)), c(Re(b), Im(b))),
    list = unlist(lapply(seq_along(a), function(i) value_kinds(a[[i]], b[[i]]))),
    if (!identical(as.vector(a), as.vector(b))) {
      if (is.atomic(a) && !identical(is.na(as.vector(a)), is.na(as.vector(b)))) "NA" else "value"
    }
  ))
  unique(kinds)
}

# Runs thunk, recording its value, warnings and error.
capture <- function(thunk) {
  warnings <- list()
  res <- tryCatch(
    withCallingHandlers(
      list(value = thunk(), error = NULL),
      warning = function(w) {
        warnings[[length(warnings) + 1L]] <<- c(paste(class(w), collapse = "/"), conditionMessage(w))
        invokeRestart("muffleWarning")
      }
    ),
    error = function(e) list(value = NULL, error = c(paste(class(e), collapse = "/"), conditionMessage(e)))
  )
  res$warnings <- warnings
  res
}

# A part of a check that may fail on its own, so that one error does not
# hide the other parts.
part <- function(expr) {
  tryCatch(expr, error = function(e) structure(conditionMessage(e), class = "part_error"))
}

compare_results <- function(want, got) {
  out <- character()
  if (is.null(want$error) && is.null(got$error)) {
    # A vector the check returned may be unreadable (PR#19354).
    vk <- tryCatch(value_kinds(want$value, got$value), error = function(e) "unreadable")
    if (length(vk)) out <- c(out, paste("value", vk, sep = ": "))
  }
  if (!identical(want$warnings, got$warnings)) {
    out <- c(out, paste("warnings:", if (length(want$warnings) != length(got$warnings)) {
      if (length(got$warnings) > length(want$warnings)) "extra" else "missing"
    } else if (!identical(lapply(want$warnings, `[[`, 1L), lapply(got$warnings, `[[`, 1L))) {
      "class"
    } else {
      "message"
    }))
  }
  if (!identical(want$error, got$error)) {
    out <- c(out, paste("error:", if (is.null(want$error)) {
      "spurious"
    } else if (is.null(got$error)) {
      "missing"
    } else if (!identical(want$error[[1L]], got$error[[1L]])) {
      "class"
    } else {
      "message"
    }))
  }
  out
}

# --- Exact sums ---------------------------------------------------------

# The correctly rounded sum of integer-valued doubles below 2^62 in
# magnitude, or NULL: each is split at 2^31 into two parts whose sums are
# exact in doubles for up to 2^21 elements, and the one addition rounds.
exact_sum <- function(v) {
  v <- unclass(v)
  if (!is.double(v) || anyNA(v) || any(!is.finite(v)) || any(v != round(v)) || any(abs(v) >= 2^62) || length(v) > 2^21) {
    return(NULL)
  }
  hi <- floor(v / 2^31)
  lo <- v - hi * 2^31
  sum(hi) * 2^31 + sum(lo)
}

# --- Classes ------------------------------------------------------------

inspect_lines <- function(x) utils::capture.output(invisible(.Internal(inspect(x, 1L, 0L))))

# The ALTREP class of a fresh vector, with a wrapper's metadata and what it
# wraps.
altrep_class_of <- function(x) {
  cls <- .Internal(altrep_class(x))
  if (is.null(cls)) {
    return("ordinary")
  }
  out <- cls[[1L]]
  lines <- inspect_lines(x)
  if (startsWith(out, "wrap_")) {
    meta <- regmatches(lines[[1L]], regexec("srt=(-?[0-9]+),no_na=([01])", lines[[1L]]))[[1L]]
    srt <- if (length(meta)) meta[[2L]] else "?"
    srt <- if (srt %in% c("1", "2")) "increasing" else if (srt %in% c("-1", "-2")) "decreasing" else "unknown"
    inner <- if (length(lines) >= 2L) lines[[2L]] else ""
    what <- if (grepl("wrapper \\[", inner)) {
      "wrapper"
    } else if (grepl("(compact)", inner, fixed = TRUE)) {
      if (grepl("INTSXP", inner)) "compact_intseq" else "compact_realseq"
    } else if (grepl("string conversion", inner, fixed = TRUE)) {
      "deferred_string"
    } else {
      "ordinary"
    }
    out <- sprintf("%s%s of %s", out, if (srt == "unknown") "" else " (sorted)", what)
  } else if (out == "deferred_string") {
    src <- if (length(lines) >= 2L) lines[[2L]] else ""
    out <- paste(out, "of", if (grepl("(compact)", src, fixed = TRUE)) {
      if (grepl("INTSXP", src)) "compact_intseq" else "compact_realseq"
    } else if (grepl("wrapper \\[", src)) {
      "wrapper"
    } else if (grepl("INTSXP", src)) "integer" else "double")
  }
  out
}

# One edge per vector, the first that applies, so that a bug is not split
# by every combination of them.
edge_class <- function(ref, case, cls = "") {
  n <- length(ref)
  a <- setdiff(names(attributes(ref)), "a")
  if ("dim" %in% a) {
    return("with dim")
  }
  # The limits of the integer type and 2^53 belong to compact sequences;
  # for other vectors they would only split one bug's fingerprints.
  if (is.numeric(ref) && grepl("compact", cls, fixed = TRUE)) {
    v <- abs(unclass(ref)[is.finite(unclass(ref))])
    if (any(v > 2^53)) {
      return("past 2^53")
    }
    if (any(v >= ar_M - 600 & v <= ar_M + 601)) {
      return("integer limits")
    }
  }
  if (is.atomic(ref) && anyNA(ref)) {
    return("NA")
  }
  o <- case$opts
  if (is.character(ref) && (o$scipen_after != o$scipen || o$OutDec_after != o$OutDec)) {
    return("options changed")
  }
  if (n == 0L) {
    return("empty")
  }
  if (n == 1L) {
    return("length 1")
  }
  if (length(a)) {
    return("with attributes")
  }
  character()
}

# The class of the vector after the base and k steps.
build_class <- function(case, k = length(case$steps)) {
  ref <- tryCatch(suppressWarnings(build_reference(case, k)), error = function(e) NULL)
  x <- tryCatch(suppressWarnings(build_altrep(case, k)), error = function(e) NULL)
  cls <- tryCatch(altrep_class_of(x), error = function(e) "unreadable")
  paste(c(cls, edge_class(ref, case, cls)), collapse = ", ")
}

# --- Checks -------------------------------------------------------------

# An index of the case's kind for a vector of length n.
resolve_index <- function(spec, n, x) {
  r <- spec$r
  pos <- if (n) (r %% n) + 1L else integer()
  switch(spec$kind,
    positive = unique(c(pos, if (n) c(1L, n))),
    negative = -unique(pos),
    logical = c(TRUE, FALSE, r[[1L]] %% 2L == 0L),
    zero = c(0L, pos),
    "NA" = c(pos[1L], NA),
    "out of range" = c(pos, n + 1L + r[[1L]] %% 3L),
    double = c(pos + 0.9, n + 0.5),
    empty = integer(),
    missing = quote(expr = ),
    compact = if (n > 1L) 2:n else seq_len(n),
    "compact descending" = if (n) n:1 else integer(),
    names = if (!is.null(names(x))) names(x)[pos] else c("n1", "a")
  )
}

subset <- function(x, i) if (identical(i, quote(expr = ))) x[] else x[i]
subassign <- function(x, i, value) {
  if (identical(i, quote(expr = ))) x[] <- value else x[i] <- value
  x
}

# The match() table: elements of the vector and one more value.
match_table <- function(spec, ref) {
  n <- length(ref)
  own <- if (n) ref[(spec$own %% n) + 1L] else ref[0L]
  extra <- spec$extra
  if (is.atomic(own) && !is.raw(own)) {
    attributes(own) <- NULL
    c(own, extra)
  } else {
    extra
  }
}

probe <- function(y) {
  list(
    is.unsorted = part(is.unsorted(y)), anyNA = part(anyNA(y)), sort = part(sort(y)),
    "sort na.last NA" = part(sort(y, na.last = NA)), order = part(order(y)),
    "order na.last NA" = part(order(y, na.last = NA)), duplicated = part(duplicated(y)),
    sum = part(sum(y))
  )
}

serial_forms <- list(
  "v2 xdr" = list(version = 2L, xdr = TRUE, ascii = FALSE),
  "v2 native" = list(version = 2L, xdr = FALSE, ascii = FALSE),
  "v2 hex" = list(version = 2L, xdr = TRUE, ascii = NA),
  "v3 xdr" = list(version = 3L, xdr = TRUE, ascii = FALSE),
  "v3 native" = list(version = 3L, xdr = FALSE, ascii = FALSE),
  "v3 hex" = list(version = 3L, xdr = TRUE, ascii = NA)
)

# Each check is function(x, p, ref, make): x is the vector to check (a new
# one, or the reference copy), p the case's arguments, make() makes a
# new x of the same kind (the reference side makes copies).
checks <- list(
  sum = function(x, p, ...) list(sum(x), sum(x, na.rm = TRUE)),
  mean = function(x, p, ...) mean(x),
  range = function(x, p, ...) list(part(range(x)), part(range(x, na.rm = TRUE))),
  min = function(x, p, ...) list(part(min(x)), part(min(x, na.rm = TRUE))),
  max = function(x, p, ...) list(part(max(x)), part(max(x, na.rm = TRUE))),
  sort = function(x, p, ...) {
    m <- if (p$method == "auto") "auto" else p$method
    if (m == "auto") sort(x, decreasing = p$decreasing, na.last = p$na.last) else sort(x, decreasing = p$decreasing, na.last = p$na.last, method = m)
  },
  order = function(x, p, ...) {
    list(
      order = part(order(x, decreasing = p$decreasing, na.last = p$na.last, method = p$method)),
      sort.list = part(sort.list(x, decreasing = p$decreasing, na.last = p$na.last, method = if (p$method == "auto") "auto" else p$method))
    )
  },
  rev = function(x, ...) rev(x),
  "[" = function(x, p, ...) subset(x, resolve_index(p$index, length(x), x)),
  "[<-" = function(x, p, ref, make) {
    i <- resolve_index(p$write, length(x), x)
    y <- x
    y <- subassign(y, i, p$value)
    list(copy = y, original = x, probe = probe(y))
  },
  "[[" = function(x, p, ...) {
    n <- length(x)
    list(part(x[[if (n) (p$k %% n) + 1L else 1L]]), part(x[[n + 1L]]), part(x[[-1L]]))
  },
  is.na = function(x, ...) is.na(x),
  anyNA = function(x, ...) anyNA(x),
  match = function(x, p, ref, ...) {
    tab <- match_table(p$table, ref)
    list(x = part(match(x, tab)), table = part(match(tab, x)), "%in%" = part(x %in% tab), self = part(match(x, x)))
  },
  unique = function(x, ...) list(unique(x), unique(x, fromLast = TRUE)),
  duplicated = function(x, ...) list(duplicated(x), duplicated(x, fromLast = TRUE), anyDuplicated(x), anyDuplicated(x, fromLast = TRUE)),
  which = function(x, p, ...) {
    n <- length(x)
    list(
      part(which(is.na(x))), part(if (n) which(x == x[[(p$k %% n) + 1L]])), part(which(x > p$cut))
    )
  },
  cumsum = function(x, ...) cumsum(x),
  as.character = function(x, ...) as.character(x),
  format = function(x, ...) list(part(format(x)), part(format(x, nsmall = 2L)), part(format(x, width = 12L))),
  print = function(x, ...) utils::capture.output(print(x)),
  paste = function(x, ...) list(paste(x), paste(x, collapse = "|"), paste0("<", x, ">")),
  identical = function(x, p, ref, ...) list(identical(x, ref), identical(ref, x), identical(x, x)),
  serialize = function(x, p, ref, make) {
    out <- lapply(serial_forms, function(f) {
      s <- part(serialize(x, NULL, version = f$version, xdr = f$xdr, ascii = f$ascii))
      if (inherits(s, "part_error")) {
        return(s)
      }
      u <- part(unserialize(s))
      if (inherits(u, "part_error")) {
        return(u)
      }
      w <- u
      if (length(w)) w[[1L]] <- w[[length(w)]]
      list(value = u, is.unsorted = part(is.unsorted(u)), anyNA = part(anyNA(u)), assigned = w)
    })
    # An assignment, a serialize() and a second assignment on a vector
    # of its own (PR#19354: "wrapper unusable after serialize").
    own <- make()
    again <- part({
      if (length(own)) own[[1L]] <- own[[length(own)]]
      s <- serialize(own, NULL)
      if (length(own)) own[[length(own)]] <- own[[1L]]
      list(own, unserialize(s))
    })
    c(out, list(again = again, original = x))
  },
  is.unsorted = function(x, ...) {
    list(
      part(is.unsorted(x)), part(is.unsorted(x, na.rm = TRUE)), part(is.unsorted(x, strictly = TRUE)),
      part(is.unsorted(x, na.rm = TRUE, strictly = TRUE))
    )
  }
)

# The arguments of a check that go into its fingerprint.
check_args <- function(name, p) {
  switch(name,
    sort = ,
    order = if (is.na(p$na.last)) " (na.last NA)" else "",
    "[" = sprintf(" (%s)", p$index$kind),
    "[<-" = sprintf(" (%s, %s)", p$write$kind, if (is.null(p$value)) "NULL" else typeof(p$value)),
    ""
  )
}

# Whether a sum() difference is the documented closed form of a
# compact_realseq (see the header).
documented_sum <- function(x, ref, want, got, cls) {
  if (!grepl("compact_realseq", cls, fixed = TRUE) || !is.null(want$error) || !is.null(got$error)) {
    return(FALSE)
  }
  exact <- exact_sum(ref)
  !is.null(exact) && is.list(got$value) && identical(double_bits(got$value[[1L]]), double_bits(exact)) &&
    identical(double_bits(got$value[[2L]]), double_bits(exact)) && identical(want$warnings, got$warnings)
}

# --- One input ----------------------------------------------------------

construct_failures <- function(case) {
  b <- case$base
  if (is.null(b$from)) {
    return(character())
  }
  x <- tryCatch(eval(b$call, baseenv()), error = function(e) e)
  label <- sprintf("construct %s", b$kind)
  if (inherits(x, "error")) {
    return(sprintf("%s: error: spurious: %s", label, b$start_class))
  }
  want <- expected_sequence(case)
  out <- character()
  if (any(abs(want) + length(want) + 2 >= 2^53)) {
    # Past 2^53 not every integer is a double, so a unit step has no
    # exact value to check (see the header).
  } else if (length(x) != length(want)) {
    out <- "length"
  } else {
    k <- double_kinds(as.double(x), want)
    if (length(k)) out <- k
  }
  if (b$kind == "colon") {
    int_valued <- b$from == round(b$from)
    want_type <- if (int_valued && all(abs(want) <= ar_M)) "integer" else "double"
    if (typeof(x) != want_type) out <- c(out, "type")
  } else if (b$kind %in% c("seq_len", "seq_along") && !is.integer(x)) {
    out <- c(out, "type")
  }
  if (length(out)) sprintf("%s: %s: %s", label, out, b$start_class) else character()
}

test_one_input <- function(data) {
  case <- decode_case(data)
  failures <- construct_failures(case)

  # The base and each step, compared one at a time: a difference is
  # reported for the first step that shows it, with the class of the
  # vector the step was given, and the checks are skipped (they would all
  # show the same difference).
  for (k in 0:length(case$steps)) {
    ref_build <- capture(function() build_reference(case, k))
    alt_build <- capture(function() build_altrep(case, k))
    what <- if (k == 0L) paste("base", case$base$kind) else paste("step", step_label(case$steps[[k]]))
    d <- compare_results(ref_build, alt_build)
    if (length(d)) {
      input_class <- if (k == 0L) case$base$start_class %||% case$base$kind else build_class(case, k - 1L)
      return(report(c(failures, paste(what, d, input_class, sep = ": "))))
    }
    if (!is.null(ref_build$error)) {
      return(report(failures))
    }
  }
  ref <- ref_build$value
  if (ar_is_altrep(ref) || (is.atomic(ref) && grepl("compact|wrapper|deferred|expanded", inspect_lines(ref)[[1L]]))) {
    stop("the reference copy is ALTREP: ", .Internal(altrep_class(ref))[[1L]])
  }
  make <- function() suppressWarnings(build_altrep(case))
  cls <- build_class(case)

  old <- options(scipen = case$opts$scipen_after, OutDec = case$opts$OutDec_after)
  on.exit(options(old))
  ref_copy <- function() ref
  for (name in names(checks)) {
    f <- checks[[name]]
    want <- capture(function() f(ref, case$p, ref, ref_copy))
    x <- make()
    got <- capture(function() f(x, case$p, ref, make))
    d <- compare_results(want, got)
    documented <- length(d) && name == "sum" && documented_sum(x, ref, want, got, cls)
    if (documented) d <- character()
    # The ordinary copy's result is the reference; the ALTREP one is R's.
    platform_output(name, got[c("value", "error", "warnings")],
      check = paste0(name, check_args(name, case$p)), reference = want[c("value", "error", "warnings")],
      documented = if (documented) "?sum: extended-precision accumulators", class = cls
    )
    # Reading the vector again can fail on its own (PR#19354).
    after <- tryCatch(value_kinds(ref, x), error = function(e) "unreadable")
    if (length(after)) d <- c(d, paste("original", after, sep = ": "))
    if (length(d)) failures <- c(failures, paste0(name, check_args(name, case$p), ": ", d, ": ", cls))
  }
  report(failures)
}

report <- function(failures) {
  if (length(failures)) {
    stop(errorCondition(paste(unique(failures), collapse = "\n"), class = "check_failure"))
  }
  invisible(NULL)
}

fuzz(platform_wrap(test_one_input), engine = "none")
