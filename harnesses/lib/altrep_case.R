# Shared by altrep_compare and its .gen.R: decode bytes into a case, build
# its vector twice (once through R's ALTREP classes, once as ordinary
# vectors), and render it as R code.
#
# Not a harness: scripts/run.R and the CI loop only pick up
# harnesses/*.R, not harnesses/lib/.
#
# A case is
#   - a base: a call that makes a vector, either a sequence (from:to,
#     seq_len(), seq_along(), seq.int() and seq() in their unit-step
#     forms, which R returns as compact_intseq or compact_realseq) or an
#     ordinary vector of one of the six atomic types, from a pool that
#     holds NA, NaN of either sign, -0, ties, integer limits and numbers
#     whose text form depends on scipen;
#   - up to three steps, each a call on `.x`: sort(), as.character()
#     (a deferred_string), as.double() and as.integer(), attributes set
#     or removed (structure(), names<-, dim<-, unname(), unclass(),
#     as.vector(), attributes<- NULL, which give wrap_* objects from 64
#     elements on), subsetting, rev(), a serialize() round trip and an
#     assignment to one element;
#   - the scipen and OutDec options when the vector is made, and those
#     in force when it is used;
#   - the arguments of the checks (indices, values, a match() table).
#
# -0 and -NaN are made from their bits, as in bc_program.R: R's byte
# compiler folds -0 constants to 0 (pedrobtz/r-bugs#29).

ar_from_bits <- function(hex) {
  bytes <- as.raw(strtoi(substring(hex, seq(1L, 15L, 2L), seq(2L, 16L, 2L)), 16L))
  readBin(bytes, "double", size = 8L, endian = "big")
}

ar_M <- .Machine$integer.max
ar_neg_zero <- ar_from_bits("8000000000000000")
ar_neg_nan <- ar_from_bits("fff8000000000000")

ar_pools <- list(
  integer = c(0L, 1L, -1L, 2L, 3L, 7L, 100L, -100L, NA, ar_M, ar_M - 1L, -ar_M, -ar_M + 1L, 46341L, 1000000L),
  double = c(
    0, ar_neg_zero, 1, -1, 2, 0.5, 0.1, 1 / 3, 2.5, 100, 1e5, 123456.7, 1e15, 1e16, 1e-5, 1e-15,
    1e22, 2^31, 2^31 - 1, -2^31, 2^53, 2^53 + 2, 1e300, 5e-324, Inf, -Inf, NA, NaN, ar_neg_nan
  ),
  logical = c(TRUE, FALSE, NA),
  character = c("a", "b", "", "NA", NA, "1", "10", "2", "1e+05", "Inf", "-0", "\u00e9"),
  complex = c(0i, 1i, 1 + 0i, complex(real = ar_neg_zero, imaginary = 0), NA, complex(real = NaN, imaginary = 1), 2 + 3i),
  raw = as.raw(c(0, 1, 2, 127, 255))
)

ar_lengths <- c(0L, 1L, 2L, 3L, 4L, 5L, 7L, 10L, 63L, 64L, 64L, 65L, 100L, 100L, 200L, 511L, 512L, 513L, 1025L)

# Starting points for sequences, by class.
ar_starts <- list(
  small = c(-3, -2, -1, 0, 1, 2, 3),
  ordinary = c(-1000, -37, 10, 100, 9999),
  "integer max" = ar_M - c(0, 1, 2, 3, 5, 64, 600),
  "integer min" = -ar_M + c(0, 1, 2, 3, 5, 64, 600),
  "past integer max" = ar_M + c(1, 2, 3, 600),
  "past integer min" = -ar_M - c(1, 2, 3, 600),
  big = c(1e10, -1e10, 1e15, -1e15, 2^52),
  "past 2^53" = c(2^53 - 4, 2^53, -2^53),
  fraction = c(0.5, -2.5, 1.25)
)

ar_scipens <- c(0L, 0L, 0L, -9L, -5L, 5L, 100L)
ar_outdecs <- c(".", ".", ".", ",")

# --- Decoding -----------------------------------------------------------

ar_int <- function(st, lo, hi) st$fdp$consume_int_in_range(as.integer(lo), as.integer(hi))
ar_one <- function(st, x) x[[ar_int(st, 1L, length(x))]]
ar_bool <- function(st) ar_int(st, 0L, 1L) == 1L
ar_pick <- function(st, weights) {
  r <- ar_int(st, 0L, sum(weights) - 1L)
  names(weights)[findInterval(r, cumsum(weights)) + 1L]
}

# A number as R code: an integer stays one (5L), a double is written so
# that it reads back as itself; -0 and NaN of either sign become calls
# that the renderer prints.
ar_num <- function(v, integer = FALSE) {
  if (integer && !is.na(v) && v == round(v) && abs(v) <= ar_M) as.integer(v) else as.double(v)
}

ar_sequence <- function(st) {
  kind <- ar_pick(st, c(colon = 6, seq_len = 1, seq_along = 1, "seq.int to" = 1, "seq.int by" = 2, "seq.int to by" = 1, "seq.int length.out" = 1, seq = 1))
  n <- ar_one(st, ar_lengths)
  start_class <- ar_pick(st, c(small = 2, ordinary = 2, "integer max" = 3, "integer min" = 3, "past integer max" = 1, "past integer min" = 1, big = 1, "past 2^53" = 1, fraction = 1))
  from <- ar_one(st, ar_starts[[start_class]])
  down <- ar_bool(st)
  int_lit <- ar_bool(st)
  if (kind %in% c("seq_len", "seq_along")) {
    n <- if (ar_bool(st)) n else ar_one(st, c(0L, 1L, 2L, 3L))
    call <- if (kind == "seq_len") call("seq_len", n) else call("seq_along", call("numeric", n))
    return(list(kind = kind, call = call, from = 1, step = 1, n = n, start_class = "small"))
  }
  if (kind == "colon" && n == 0L) n <- 1L
  step <- if (down) -1 else 1
  to <- from + step * (n - 1)
  f <- ar_num(from, int_lit)
  t <- ar_num(to, int_lit)
  sgn <- if (int_lit && is.integer(f)) as.integer(step) else step
  nn <- if (int_lit) as.integer(n) else as.double(n)
  call <- switch(kind,
    colon = call(":", f, t),
    "seq.int to" = call("seq.int", f, t),
    "seq.int by" = as.call(list(as.name("seq.int"), f, by = sgn, length.out = nn)),
    "seq.int to by" = as.call(list(as.name("seq.int"), to = t, by = sgn, length.out = nn)),
    "seq.int length.out" = {
      step <- 1
      to <- from + n - 1
      as.call(list(as.name("seq.int"), f, length.out = nn))
    },
    seq = call("seq", f, t)
  )
  if (kind %in% c("seq.int to", "seq") && n == 0L) {
    # from:to and seq(from, to) are never empty.
    to <- from
    call[[3L]] <- f
  }
  if (kind %in% c("colon", "seq.int to", "seq")) {
    # Past 2^53 to is rounded, and the length follows it (?Colon: "to
    # will be included if it differs from from by an integer up to a
    # numeric fuzz of about 1e-10").
    n <- floor(abs(to - from) + 1e-10) + 1
  }
  list(kind = kind, call = call, from = from, step = step, n = n, start_class = start_class)
}

ar_vector <- function(st) {
  type <- ar_pick(st, c(integer = 4, double = 5, logical = 1, character = 2, complex = 1, raw = 1))
  n <- ar_one(st, ar_lengths)
  pool <- ar_pools[[type]]
  k <- ar_int(st, 1L, 6L)
  vals <- pool[vapply(seq_len(k), function(i) ar_int(st, 1L, length(pool)), 0L)]
  call <- if (n == length(vals)) {
    vals
  } else {
    call("rep_len", vals, n)
  }
  list(kind = paste(type, "vector"), call = call, n = n, type = type)
}

# The steps, as calls on .x. Each is evaluated with .x the only reference
# to the vector, so an assignment can modify it in place.
ar_step <- function(st) {
  kind <- ar_pick(st, c(
    sort = 5, as.character = 4, as.double = 1, as.integer = 1, structure = 3, "names<-" = 2,
    "dim<-" = 1, unname = 1, unclass = 1, as.vector = 1, "attributes<- NULL" = 1, subset = 2,
    rev = 1, serialize = 2, assign = 2
  ))
  x <- quote(.x)
  switch(kind,
    sort = {
      args <- list(as.name("sort"), x)
      if (ar_bool(st)) args$decreasing <- TRUE
      args$na.last <- ar_one(st, list(NA, TRUE, FALSE))
      method <- ar_one(st, c("default", "default", "radix", "shell"))
      if (method != "default") args$method <- method
      as.call(args)
    },
    as.character = call("as.character", x),
    as.double = call("as.double", x),
    as.integer = call("as.integer", x),
    structure = as.call(list(as.name("structure"), x, a = 1L)),
    "names<-" = call("names<-", x, quote(paste0("n", seq_along(.x)))),
    "dim<-" = call("dim<-", x, quote(length(.x))),
    unname = call("unname", x),
    unclass = call("unclass", x),
    as.vector = call("as.vector", x),
    "attributes<- NULL" = call("attributes<-", x, NULL),
    subset = call("[", x, ar_one(st, list(
      quote(-1L), quote(-length(.x)), quote(seq_len(length(.x) %/% 2L)), quote(c(TRUE, FALSE)),
      quote(!is.na(.x)), quote(0L), quote(c(2L, 1L)), quote(length(.x):1L), quote(seq_along(.x))
    ))),
    rev = call("rev", x),
    serialize = call("unserialize", call("serialize", x, NULL)),
    assign = {
      i <- ar_one(st, list(1L, 2L, quote(length(.x)), quote(length(.x) + 1L), quote(length(.x) %/% 2L + 1L)))
      v <- ar_one(st, list(NA, 0L, -1L, ar_M, 1.5, ar_neg_zero, NaN, "z", TRUE, quote(.x[[1L]])))
      call("{", call("<-", call("[[", x, i), v), x)
    }
  )
}

# The arguments of the checks; indices are kept as plain numbers and
# resolved against the vector's length when the check runs.
ar_params <- function(st) {
  list(
    decreasing = ar_bool(st),
    na.last = ar_one(st, list(TRUE, FALSE, NA)),
    method = ar_one(st, c("auto", "radix", "shell")),
    index = list(kind = ar_pick(st, c(
      positive = 4, negative = 2, logical = 2, zero = 1, "NA" = 1, "out of range" = 1,
      double = 1, empty = 1, missing = 1, compact = 2, "compact descending" = 1, names = 1
    )), r = vapply(1:3, function(i) ar_int(st, 0L, 1000L), 0L)),
    write = list(kind = ar_pick(st, c(positive = 3, "out of range" = 1, negative = 1, logical = 1, names = 1)), r = vapply(1:2, function(i) ar_int(st, 0L, 1000L), 0L)),
    value = ar_one(st, list(NA, 0L, -1L, ar_M, -ar_M, 1.5, ar_neg_zero, NaN, Inf, "z", "1", TRUE, 1i, as.raw(1), NULL, c(1L, 2L))),
    k = ar_int(st, 0L, 1000L),
    table = list(
      own = vapply(1:3, function(i) ar_int(st, 0L, 1000L), 0L),
      extra = ar_one(st, list(NA, NaN, ar_neg_zero, 0, 1L, ar_M, "1", "NA", TRUE, ar_neg_nan, c(NA, NaN), 2^31, 1e15, "1e+15", "100000"))
    ),
    cut = ar_one(st, list(0L, 1, -1, ar_M - 2L, 2^31, NA, "5"))
  )
}

decode_case <- function(bytes) {
  st <- new.env()
  st$fdp <- zufuzz::fuzzed_data_provider(bytes)
  base <- if (ar_int(st, 0L, 3L) > 0L) ar_sequence(st) else ar_vector(st)
  nsteps <- ar_one(st, c(0L, 0L, 1L, 1L, 1L, 2L, 2L, 3L))
  steps <- lapply(seq_len(nsteps), function(i) ar_step(st))
  opts <- list(
    scipen = ar_one(st, ar_scipens), OutDec = ar_one(st, ar_outdecs),
    scipen_after = NA, OutDec_after = NA
  )
  opts$scipen_after <- if (ar_int(st, 0L, 3L) == 0L) ar_one(st, ar_scipens) else opts$scipen
  opts$OutDec_after <- if (ar_int(st, 0L, 3L) == 0L) ar_one(st, ar_outdecs) else opts$OutDec
  list(base = base, steps = steps, opts = opts, p = ar_params(st))
}

# --- Rendering ----------------------------------------------------------

# deparse() writes -0 as 0 and loses the sign of NaN, so constants are
# rewritten first.
ar_code <- function(e) {
  fix <- function(e) {
    if (is.call(e)) {
      e[] <- lapply(as.list(e), fix)
      return(e)
    }
    if (is.double(e) && length(e) && !is.null(e)) {
      bits <- vapply(e, function(v) paste(rev(as.character(writeBin(v, raw(), size = 8L, endian = "little"))), collapse = ""), "")
      special <- bits == "8000000000000000" | (is.nan(e) & substr(bits, 1L, 1L) == "f")
      if (any(special)) {
        parts <- lapply(seq_along(e), function(i) {
          if (bits[[i]] == "8000000000000000") quote(-0) else if (special[[i]]) quote(-NaN) else e[[i]]
        })
        return(if (length(e) == 1L) parts[[1L]] else as.call(c(list(as.name("c")), parts)))
      }
    }
    e
  }
  paste(deparse(fix(e), width.cutoff = 500L, control = c("keepNA", "keepInteger", "niceNames", "showAttributes", "hexNumeric")), collapse = " ")
}

render_case <- function(case) {
  lines <- character()
  o <- case$opts
  if (o$scipen != 0L || o$OutDec != ".") lines <- c(lines, sprintf("options(scipen = %d, OutDec = \"%s\")", o$scipen, o$OutDec))
  lines <- c(lines, paste(".x <-", ar_readable(case$base$call)))
  for (s in case$steps) lines <- c(lines, paste(".x <-", ar_readable(s)))
  if (o$scipen_after != o$scipen || o$OutDec_after != o$OutDec) {
    lines <- c(lines, sprintf("options(scipen = %d, OutDec = \"%s\")", o$scipen_after, o$OutDec_after))
  }
  lines
}

ar_readable <- function(e) {
  s <- ar_code(e)
  # Integers and doubles written by deparse(control = "hexNumeric") are
  # exact; show them in decimal when that is exact too.
  m <- gregexpr("0x[0-9a-f.]+p[+-]?[0-9]+", s)
  hex <- regmatches(s, m)[[1L]]
  if (length(hex)) {
    dec <- vapply(hex, function(h) {
      v <- as.numeric(h)
      d <- format(v, digits = 17L)
      if (identical(as.numeric(d), v)) d else h
    }, "")
    regmatches(s, m) <- list(dec)
  }
  s
}

# --- Building -----------------------------------------------------------

ar_with_options <- function(scipen, OutDec, expr) {
  old <- options(scipen = scipen, OutDec = OutDec)
  on.exit(options(old))
  expr
}

# An ordinary vector with the same elements and attributes, made without
# ALTREP: readBin() of the bytes for numbers, element by element for the
# rest, into a vector allocated by vector(). altrep_compare checks that
# the result is not ALTREP.
ar_materialise <- function(v) {
  if (!is.atomic(v) || is.null(v)) {
    return(v)
  }
  n <- length(v)
  out <- switch(typeof(v),
    integer = readBin(writeBin(as.vector(v), raw()), "integer", n),
    double = readBin(writeBin(as.vector(v), raw()), "double", n),
    complex = readBin(writeBin(as.vector(v), raw()), "complex", n),
    logical = {
      r <- vector("logical", n)
      for (i in seq_len(n)) r[[i]] <- v[[i]]
      r
    },
    raw = {
      r <- vector("raw", n)
      for (i in seq_len(n)) r[[i]] <- v[[i]]
      r
    },
    character = {
      r <- vector("character", n)
      for (i in seq_len(n)) r[[i]] <- v[[i]]
      r
    }
  )
  # One attr<- at a time: attributes<- wraps a vector that is
  # referenced at all (do_attributesgets()), attr<- only a shared one.
  a <- attributes(v)
  for (nm in names(a)) attr(out, nm) <- a[[nm]]
  out
}

ar_is_altrep <- function(v) !is.null(.Internal(altrep_class(v)))

# Runs the steps on .x, in an environment where .x is the only reference.
ar_run_steps <- function(v, steps, reference) {
  env <- new.env(parent = baseenv())
  for (s in steps) {
    if (reference && identical(s, quote(as.character(.x)))) {
      # The eager conversion: coerceVector() converts at once when the
      # vector has attributes (coerce.c), and as.character() drops them.
      s <- quote(as.character(structure(.x, ar_eager = TRUE)))
    }
    assign(".x", v, envir = env)
    v <- NULL
    v <- eval(s, env)
    rm(".x", envir = env)
    if (reference) v <- ar_materialise(v)
  }
  v
}

# The vector through R's own classes after the base and the first k
# steps (all of them by default). Every call makes a new one.
build_altrep <- function(case, k = length(case$steps)) {
  ar_with_options(case$opts$scipen, case$opts$OutDec, {
    v <- eval(case$base$call, baseenv())
    ar_run_steps(v, case$steps[seq_len(k)], reference = FALSE)
  })
}

# The same vector, materialised after the base and after every step.
build_reference <- function(case, k = length(case$steps)) {
  ar_with_options(case$opts$scipen, case$opts$OutDec, {
    v <- ar_materialise(eval(case$base$call, baseenv()))
    ar_run_steps(v, case$steps[seq_len(k)], reference = TRUE)
  })
}

# A step's name in a fingerprint: the function, with sort()'s arguments,
# the index of a subset and the type of an assigned value.
step_label <- function(s) {
  f <- if (is.call(s)) as.character(s[[1L]])[[1L]] else "?"
  if (f == "sort") {
    a <- as.list(s)
    sprintf("sort (decreasing %s, na.last %s)", isTRUE(a$decreasing), a$na.last)
  } else if (f == "[") {
    sprintf("[ (%s)", paste(deparse(s[[3L]]), collapse = ""))
  } else if (f == "{") {
    v <- s[[2L]][[3L]]
    sprintf("[[<- (%s)", if (is.language(v)) "own element" else typeof(v))
  } else if (f == "unserialize") {
    "serialize"
  } else {
    f
  }
}

# What a sequence holds, by arithmetic in doubles: from + step * (i - 1).
expected_sequence <- function(case) {
  b <- case$base
  out <- vector("double", b$n)
  for (i in seq_len(b$n)) out[[i]] <- b$from + b$step * (i - 1)
  out
}
