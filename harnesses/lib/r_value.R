# Shared by serialize_roundtrip and deparse_roundtrip (and their .gen.R
# files): decode bytes into an R value, classify a value without showing
# it, and compare two values structurally.
#
# Not a harness: scripts/run.R and the CI loop only pick up
# harnesses/*.R, not harnesses/lib/.

# --- Decoding -----------------------------------------------------------
#
# decode_value(bytes, mode) turns bytes into one R value, deterministically,
# so that an artifact replays. zufuzz's fuzzed_data_provider() splits the
# bytes, and its R object generator (consume_object(r_object(...))) makes
# the atomic vectors and lists, with its "nasty" values: NA of every type,
# NaN, +-Inf, -0, zero-length vectors, names and encoding marks.
#
# zufuzz's generator makes only logical, integer, double, character, list
# and NULL, all materialized. The rest is made here: complex, raw, doubles
# from arbitrary bits (NaN payloads, subnormals), latin1- and bytes-marked
# strings, ALTREP compact sequences, deferred strings and wrappers,
# factors, data frames, arbitrary attributes, pairlists, symbols, calls,
# expression vectors, primitives, closures (some byte-compiled),
# environments (with sharing, cycles, locking and active bindings) and the
# environments R serializes by reference.
#
# mode = "serialize" makes everything. mode = "deparse" keeps to what
# deparse() can represent, which leaves out:
#   - environments, which ?.deparseOpts ("warnIncomplete") lists among
#     the "exotic objects [that] can not be deparsed properly";
#   - strings marked "bytes", which ?Encoding says are "never converted to
#     a character encoding (so writing them to a text file is supported
#     only by writeLines(useBytes = TRUE))", and deparse() writes text;
#   - language the parser does not produce from ordinary syntax. deparse()
#     is "a kind of inverse to parse" (?deparse), so code is made as text
#     from R's grammar and parsed (gen_code()): calls, symbols, closures and
#     expression vectors are what parse() returns. Calls built by hand are
#     not: quote(f(-1)) can hold the number -1, which no text parses to,
#     and `*`(`+`(a, b), c) deparses as (a + b) * c, which parses with a
#     `(` call in it. Malformed special forms are left out too: `if`(1)
#     parses from backticks, but deparses as if (1) NULL, and no syntax
#     for if makes it.
#   - byte-compiled closures: deparse() writes formals and body, never
#     byte code, and parse() never compiles.

value_spec <- function(depth) {
  zufuzz::r_object(
    types = c("logical", "integer", "double", "character", "list", "NULL"),
    max_len = 6L, max_depth = depth, validity = "nasty"
  )
}

decode_value <- function(bytes, mode = c("serialize", "deparse")) {
  mode <- match.arg(mode)
  state <- new.env()
  state$fdp <- zufuzz::fuzzed_data_provider(bytes)
  state$mode <- mode
  state$envs <- list()
  gen_value(state, depth = 3L)
}

# zufuzz's generator marks some strings "bytes"; deparse mode unmarks them
# (see above), in values and names alike.
from_zufuzz <- function(state, spec) {
  x <- state$fdp$consume_object(spec)
  if (state$mode == "deparse") unmark_bytes(x) else x
}

unmark_bytes <- function(x) {
  if (is.character(x)) {
    bytes <- !is.na(x) & Encoding(x) == "bytes"
    x[bytes] <- vapply(x[bytes], function(s) {
      Encoding(s) <- "unknown"
      s
    }, "", USE.NAMES = FALSE)
  } else if (is.list(x)) {
    for (i in seq_along(x)) {
      if (!is.null(x[[i]])) x[[i]] <- unmark_bytes(x[[i]])
    }
  }
  if (!is.null(names(x))) {
    names(x) <- unmark_bytes(names(x))
  }
  x
}

# Whether element i of a list is the empty argument (quote(expr = )),
# which cannot be bound to a variable and used.
is_empty_at <- function(l, i) identical(unname(l[i]), list(quote(expr = )))

pick <- function(state, weights) {
  # A weighted choice from one integer; exhausted input gives the first.
  r <- state$fdp$consume_int_in_range(0L, sum(weights) - 1L)
  names(weights)[findInterval(r, cumsum(weights)) + 1L]
}

int_in <- function(state, lo, hi) state$fdp$consume_int_in_range(lo, hi)

flip <- function(state) state$fdp$consume_bool()

gen_value <- function(state, depth) {
  serialize_mode <- state$mode == "serialize"
  weights <- c(
    zufuzz = 6, double_bits = 2, complex = 2, raw = 1, strings = 2,
    altrep = 2, factor = 1, data_frame = 1, symbol = 1, call = 2,
    primitive = 1,
    by_reference = if (serialize_mode) 1 else 0,
    env_again = if (serialize_mode && length(state$envs)) 1 else 0,
    list = if (depth > 0) 2 else 0,
    pairlist = if (depth > 0) 1 else 0,
    attributes = if (depth > 0) 3 else 0,
    expression = if (depth > 0) 1 else 0,
    closure = if (depth > 0) 2 else 0,
    environment = if (serialize_mode && depth > 0) 2 else 0
  )
  weights <- weights[weights > 0]
  switch(pick(state, weights),
    zufuzz = from_zufuzz(state, value_spec(min(depth, 2L))),
    double_bits = vapply(seq_len(int_in(state, 0L, 5L)), function(i) gen_double(state), 0),
    complex = gen_complex(state),
    raw = state$fdp$consume_bytes(int_in(state, 0L, 8L)),
    strings = vapply(seq_len(int_in(state, 0L, 4L)), function(i) gen_string(state), ""),
    altrep = gen_altrep(state),
    factor = gen_factor(state),
    data_frame = gen_data_frame(state),
    symbol = gen_symbol(state),
    call = if (serialize_mode) gen_call(state, depth) else parse_code(gen_code(state, depth)),
    primitive = gen_primitive(state),
    by_reference = gen_by_reference(state),
    env_again = state$envs[[int_in(state, 1L, length(state$envs))]],
    list = gen_list(state, depth),
    pairlist = {
      l <- gen_list(state, depth)
      if (length(l)) as.pairlist(l) else NULL
    },
    attributes = gen_attributes(state, depth),
    expression = if (serialize_mode) {
      as.expression(lapply(seq_len(int_in(state, 0L, 3L)), function(i) gen_parsed(state, depth - 1L)))
    } else {
      parse_code(vapply(seq_len(int_in(state, 0L, 3L)), function(i) gen_code(state, depth - 1L), ""), all = TRUE)
    },
    closure = if (serialize_mode) gen_closure(state, depth) else gen_code_closure(state, depth),
    environment = gen_environment(state, depth)
  )
}

# Doubles: the special values, arbitrary bits (any NaN payload, any
# subnormal) and short decimals.
# -0 and -NaN are made from their bits. Written as constants next to 0
# and NaN, R's byte compiler (which the JIT applies to this function after
# its first calls) folds c(0, -0) to c(0, 0) and c(NaN, -NaN) to
# c(NaN, NaN), so the same input would decode differently in one process
# (pedrobtz/r-bugs#29). corpus/deparse_roundtrip/seed-minus-zero decodes
# to -0 through here.
from_bits8 <- function(hex) {
  readBin(as.raw(strtoi(substring(hex, seq(1L, 15L, 2L), seq(2L, 16L, 2L)), 16L)), "double", size = 8L, endian = "big")
}

# 10^k by repeated multiplication or division: IEEE operations, the same
# on every platform, where `^` calls the C library's pow().
exact_scale <- function(i, k) {
  p <- 1
  for (j in seq_len(abs(k))) p <- p * 10
  if (k >= 0) i * p else i / p
}

special_doubles <- function() {
  from_bits <- function(hi) readBin(as.raw(c(0, 0, 0, 0, 0, 0, hi)), "double", size = 8L, endian = "little")
  c(
    NA_real_, NaN, from_bits(c(0xf8, 0xff)), Inf, -Inf, 0, from_bits(c(0x00, 0x80)), .Machine$double.xmin,
    2^-1074, .Machine$double.xmax, -.Machine$double.xmax,
    # 0.1 from its bits: R's parser rounds decimal text differently by
    # platform (rbugs-4a, rbugs-7), and Stage 9 compares platforms.
    from_bits8("3fb999999999999a"), 1 / 3, 2^53, 2^53 + 2
  )
}

gen_double <- function(state) {
  switch(pick(state, c(special = 3, bits = 3, decimal = 2)),
    special = state$fdp$pick_value(special_doubles()),
    bits = {
      b <- state$fdp$consume_bytes(8L)
      readBin(c(b, raw(8L - length(b))), "double", size = 8L, endian = "little")
    },
    decimal = exact_scale(int_in(state, -99999L, 99999L), int_in(state, -30L, 30L))
  )
}

gen_complex <- function(state) {
  n <- int_in(state, 0L, 4L)
  re <- vapply(seq_len(n), function(i) gen_double(state), 0)
  im <- vapply(seq_len(n), function(i) gen_double(state), 0)
  complex(real = re, imaginary = im)
}

# A string with a chosen encoding mark. Bytes from the input; NUL bytes
# are dropped, since R strings cannot hold them.
gen_string <- function(state) {
  kinds <- c(
    na = 1, ascii = 3, utf8 = 3, latin1 = 2, native_invalid = 1,
    bytes = if (state$mode == "serialize") 2 else 0
  )
  kind <- pick(state, kinds[kinds > 0])
  if (kind == "na") {
    return(NA_character_)
  }
  n <- int_in(state, 0L, 6L)
  if (kind %in% c("ascii", "utf8")) {
    return(state$fdp$consume_string(n, encoding = if (kind == "ascii") "ascii" else "utf8"))
  }
  b <- state$fdp$consume_bytes(n)
  b <- b[b != as.raw(0L)]
  if (kind == "native_invalid") {
    b <- c(b, as.raw(0xff))
  }
  # Deparsing translates a latin1 string. ?Encoding: bytes 0x80 to 0x9F
  # are "undefined (or used for control characters) in the ISO 8859-1
  # character set. How such characters are interpreted is system-dependent
  # but as from R 3.5.0 they are if possible interpreted as per Windows
  # codepage 1252". It is not possible for the five bytes CP1252 leaves
  # undefined, and macOS writes them as "<81>" where Windows does not, so
  # they are left out here.
  if (kind == "latin1" && state$mode == "deparse") {
    b <- b[!b %in% as.raw(c(0x81, 0x8d, 0x8f, 0x90, 0x9d))]
  }
  s <- rawToChar(b)
  Encoding(s) <- switch(kind, latin1 = "latin1", bytes = "bytes", "unknown")
  s
}

gen_identifier <- function(state) {
  switch(pick(state, c(plain = 4, nonsyntactic = 2, dots = 1)),
    plain = state$fdp$pick_value(c("a", "b", "x", "y", "f", "g", "T", "F", "NULL1", ".x", "if1")),
    nonsyntactic = {
      s <- gen_string(state)
      if (is.na(s) || !nzchar(s) || Encoding(s) == "bytes") {
        "a b"
      } else {
        # enc2utf8() translates a latin1 string, and ?Encoding leaves bytes
        # 0x80 to 0x9F to the system (CP1252 where it can; macOS and Linux
        # write the five bytes CP1252 leaves undefined as "<81>", Windows
        # does not), so they are left out, as in gen_string().
        if (Encoding(s) == "latin1") {
          b <- charToRaw(s)
          s <- rawToChar(b[!b %in% as.raw(c(0x81, 0x8d, 0x8f, 0x90, 0x9d))])
          Encoding(s) <- "latin1"
        }
        # a string of only those bytes leaves nothing, and as.name("")
        # is an error
        if (nzchar(s)) enc2utf8(s) else "a b"
      }
    },
    dots = state$fdp$pick_value(c("...", "..1", "..2", "_x", "1x", "if", "function", "TRUE"))
  )
}

gen_symbol <- function(state) as.name(gen_identifier(state))

gen_altrep <- function(state) {
  from <- int_in(state, -5L, 5L)
  to <- int_in(state, -5L, 5L)
  switch(pick(state, c(intseq = 2, intseq_edge = 1, realseq = 1, deferred = 2, wrapper = 2)),
    intseq = from:to,
    intseq_edge = (.Machine$integer.max - 3L):(.Machine$integer.max - 3L + abs(to) %% 4L),
    realseq = (1e10 + from):(1e10 + to),
    deferred = if (flip(state)) as.character(from:to) else as.character((1e10 + from):(1e10 + to)),
    wrapper = {
      v <- from_zufuzz(state, value_spec(0L))
      if (is.null(v) || !is.atomic(v)) v <- c(1.5, NA)
      .Internal(wrap_meta(v, NA_integer_, 0L))
    }
  )
}

gen_factor <- function(state) {
  nlev <- int_in(state, 0L, 4L)
  levels <- unique(vapply(seq_len(nlev), function(i) {
    s <- gen_string(state)
    if (is.na(s)) "NA" else s
  }, ""))
  n <- int_in(state, 0L, 5L)
  codes <- vapply(seq_len(n), function(i) {
    if (!length(levels) || int_in(state, 0L, 5L) == 0L) NA_integer_ else int_in(state, 1L, length(levels))
  }, 0L)
  structure(codes, levels = levels, class = if (flip(state)) c("ordered", "factor") else "factor")
}

gen_data_frame <- function(state) {
  nrow <- int_in(state, 0L, 3L)
  ncol <- int_in(state, 0L, 3L)
  cols <- lapply(seq_len(ncol), function(i) {
    v <- from_zufuzz(state, zufuzz::r_object(
      types = c("logical", "integer", "double", "character"),
      max_len = 6L, max_depth = 0L, names = FALSE
    ))
    if (!length(v)) v <- NA
    rep_len(v, nrow)
  })
  names(cols) <- make.unique(vapply(seq_len(ncol), function(i) gen_identifier(state), ""))
  structure(cols, class = "data.frame", row.names = .set_row_names(nrow))
}

gen_primitive <- function(state) {
  .Primitive(state$fdp$pick_value(c("sum", "if", "length", "+", "[", "c", "function", "return")))
}

gen_by_reference <- function(state) {
  switch(pick(state, c(global = 1, empty = 1, base = 1, ns_base = 1, ns_stats = 1, pkg_stats = 1)),
    global = globalenv(),
    empty = emptyenv(),
    base = baseenv(),
    ns_base = .BaseNamespaceEnv,
    ns_stats = asNamespace("stats"),
    pkg_stats = as.environment("package:stats")
  )
}

gen_list <- function(state, depth) {
  n <- int_in(state, 0L, 4L)
  l <- lapply(seq_len(n), function(i) gen_value(state, depth - 1L))
  if (n && flip(state)) {
    names(l) <- vapply(seq_len(n), function(i) {
      if (int_in(state, 0L, 3L) == 0L) "" else gen_identifier(state)
    }, "")
  }
  l
}

# What the parser can produce, as an argument of a call or a body.
gen_parsed <- function(state, depth) {
  weights <- c(constant = 3, symbol = 3, empty = 0, call = if (depth > 0) 3 else 0)
  switch(pick(state, weights[weights > 0]),
    constant = gen_parsed_constant(state),
    symbol = gen_symbol(state),
    call = gen_call(state, depth)
  )
}

gen_parsed_constant <- function(state) {
  switch(pick(state, c(double = 3, integer = 2, string = 2, logical = 2, null = 1)),
    double = {
      x <- gen_double(state)
      if (is.finite(x) && !identical(x, -0)) abs(x) else 1
    },
    integer = int_in(state, 0L, .Machine$integer.max),
    string = {
      s <- gen_string(state)
      if (is.na(s)) "NA" else s
    },
    logical = state$fdp$pick_value(c(TRUE, FALSE, NA)),
    null = NULL
  )
}

call_heads <- c(
  "f", "g", "+", "-", "*", "/", "^", "<-", "<<-", "=", "==", "!", "&&", "||",
  "if", "for", "while", "repeat", "function", "(", "{", "[", "[[", "$", "@", "~",
  "?", ":", "::", ":::", "%in%", "%%", "|", "&", "next", "break", "a b", "->"
)

gen_call <- function(state, depth) {
  head <- as.name(state$fdp$pick_value(call_heads))
  n <- int_in(state, 0L, 3L)
  args <- vector("list", n)
  for (i in seq_len(n)) {
    if (int_in(state, 0L, 6L) == 0L) {
      args[i] <- list(quote(expr = ))
    } else if (state$mode == "serialize" && int_in(state, 0L, 3L) == 0L) {
      v <- gen_value(state, max(depth - 1L, 0L))
      args[i] <- list(v)
    } else {
      v <- gen_parsed(state, depth - 1L)
      args[i] <- list(v)
    }
  }
  if (n && flip(state)) {
    names(args) <- vapply(seq_len(n), function(i) {
      if (flip(state)) "" else gen_identifier(state)
    }, "")
  }
  as.call(c(list(head), args))
}

gen_closure <- function(state, depth) {
  n <- int_in(state, 0L, 3L)
  formals <- vector("list", n)
  for (i in seq_len(n)) {
    if (flip(state)) {
      formals[i] <- list(quote(expr = ))
    } else {
      v <- gen_parsed(state, depth - 1L)
      formals[i] <- list(v)
    }
  }
  names(formals) <- make.unique(vapply(seq_len(n), function(i) gen_identifier(state), ""))
  body <- gen_parsed(state, depth - 1L)
  env <- if (state$mode == "serialize") {
    if (flip(state)) gen_by_reference(state) else gen_environment(state, depth - 1L)
  } else {
    globalenv()
  }
  f <- as.function(c(formals, list(body)), envir = baseenv())
  if (state$mode == "serialize" && int_in(state, 0L, 3L) == 0L) {
    # Compiled where the compiler can look things up; the environment is
    # set afterwards, which keeps the byte code.
    f <- tryCatch(compiler::cmpfun(f), error = function(e) f)
  }
  environment(f) <- env
  f
}

gen_environment <- function(state, depth) {
  parent <- if (length(state$envs) && flip(state)) {
    state$envs[[int_in(state, 1L, length(state$envs))]]
  } else {
    gen_by_reference(state)
  }
  e <- new.env(parent = parent)
  state$envs[[length(state$envs) + 1L]] <- e
  n <- int_in(state, 0L, 3L)
  for (i in seq_len(n)) {
    name <- gen_identifier(state)
    kind <- pick(state, c(value = 6, self = 1, active = 1))
    if (exists(name, envir = e, inherits = FALSE)) {
      next
    }
    switch(kind,
      value = assign(name, gen_value(state, max(depth - 1L, 0L)), envir = e),
      self = assign(name, e, envir = e),
      active = makeActiveBinding(name, as.function(list(gen_parsed_constant(state)), envir = baseenv()), e)
    )
  }
  if (int_in(state, 0L, 3L) == 0L) {
    lockEnvironment(e, bindings = flip(state))
  }
  e
}

gen_attributes <- function(state, depth) {
  x <- gen_value(state, depth - 1L)
  if (is.null(x) || is.symbol(x) || is.primitive(x)) {
    return(x)
  }
  for (i in seq_len(int_in(state, 1L, 3L))) {
    kind <- pick(state, c(names = 2, dim = 2, class = 2, comment = 1, other = 3))
    value <- switch(kind,
      names = vapply(seq_along(x), function(j) {
        if (int_in(state, 0L, 5L) == 0L) NA_character_ else gen_identifier(state)
      }, ""),
      dim = {
        n <- length(x)
        if (n %% 2L == 0L && n && flip(state)) c(2L, n %/% 2L) else n
      },
      class = state$fdp$pick_value(list("foo", c("bar", "foo"), "data.frame", "factor", "Date", "noquote")),
      comment = gen_string(state),
      other = gen_value(state, depth - 1L)
    )
    name <- switch(kind,
      other = {
        s <- gen_identifier(state)
        if (s %in% c("names", "dim", "dimnames", "class", "comment", "levels", "tsp", "row.names")) "other" else s
      },
      kind
    )
    # In deparse mode, names on a call would be its argument tags, which
    # is not what the parser makes.
    if (state$mode == "deparse" && is.language(x) && name %in% c("names", "dim")) {
      next
    }
    # An environment's attribute may not lead back to an environment: an
    # environment that holds itself in an attribute makes R's own
    # x[[i]] <- e overflow the C stack, which kills the harness
    # (pedrobtz/r-bugs#18).
    if (is.environment(x) && holds_env(value)) {
      next
    }
    x <- tryCatch(
      {
        attr(x, name) <- value
        x
      },
      error = function(e) x
    )
  }
  # ?names: "For a one-dimensional array the names attribute really is
  # dimnames[[1]]", so structure() turns names on a 1-d array into
  # dimnames. Deparse mode does not make both. (attr(x, "names") of a 1-d
  # array reads dimnames[[1]], so the attribute list is asked instead.)
  if (state$mode == "deparse" && length(attr(x, "dim")) == 1L && "names" %in% names(attributes(x))) {
    attr(x, "dim") <- NULL
  }
  # ?dimnames: "It is possible that all components are NULL: such dimnames
  # may get converted to NULL", which structure() does.
  dn <- attr(x, "dimnames")
  if (state$mode == "deparse" && is.list(dn) && all(vapply(dn, is.null, NA))) {
    attr(x, "dimnames") <- NULL
  }
  x
}

holds_env <- function(v, depth = 0L) {
  if (is.environment(v) || is.function(v) && !is.primitive(v)) {
    return(TRUE)
  }
  if (depth > 50L) {
    return(TRUE)
  }
  parts <- if (is.list(v) || is.pairlist(v) || is.language(v) || is.expression(v)) {
    l <- as.list(unclass_safe(v))
    l[!vapply(seq_along(l), function(i) is_empty_at(l, i), NA)]
  } else {
    list()
  }
  any(vapply(c(parts, unname(attributes(v))), holds_env, NA, depth = depth + 1L))
}

# --- Classes ------------------------------------------------------------
#
# A class names the kind of a value, never the value. A mismatch is
# classed by the first node where the two values differ, so a bug in how
# NaN payloads travel gives "double: NaN payload" whatever it sits inside.

double_class <- function(x) {
  if (is.na(x) && !is.nan(x)) {
    bits <- writeBin(x, raw(), size = 8L, endian = "little")
    if (identical(bits, writeBin(NA_real_, raw(), size = 8L, endian = "little"))) "NA" else "NA payload"
  } else if (is.nan(x)) {
    bits <- writeBin(x, raw(), size = 8L, endian = "little")
    if (identical(bits, writeBin(NaN, raw(), size = 8L, endian = "little"))) "NaN" else "NaN payload"
  } else if (is.infinite(x)) {
    "Inf"
  } else if (identical(x, 0) && 1 / x < 0) {
    "-0"
  } else if (x == 0) {
    "0"
  } else if (abs(x) < .Machine$double.xmin) {
    "subnormal"
  } else {
    "ordinary"
  }
}

string_class <- function(s) {
  if (is.na(s)) {
    return("NA")
  }
  enc <- Encoding(s)
  if (enc != "unknown") {
    return(enc)
  }
  if (all(charToRaw(s) < as.raw(0x80))) "ASCII" else if (validUTF8(s)) "native" else "native invalid"
}

element_class <- function(x, i) {
  switch(typeof(x),
    double = double_class(x[[i]]),
    complex = {
      # NA_complex_ has both parts NA. A number with one non-finite part
      # is classed by that part (NA, NaN included, or infinite) and its
      # finite part, whose digits deparse() writes.
      re <- Re(x[[i]])
      im <- Im(x[[i]])
      rank <- c("NA payload", "NaN payload", "NA", "NaN", "Inf", "subnormal", "-0", "ordinary", "0")
      worst <- function(parts) parts[order(match(parts, rank))][[1L]]
      if (is.na(re) && is.na(im)) {
        worst(c(double_class(re), double_class(im)))
      } else if (is.finite(re) != is.finite(im)) {
        other <- if (is.finite(re)) im else re
        paste(if (is.na(other)) "NA and" else "infinite and", double_class(if (is.finite(re)) re else im))
      } else {
        worst(c(double_class(re), double_class(im)))
      }
    },
    character = string_class(x[[i]]),
    integer = if (is.na(x[[i]])) "NA" else "ordinary",
    logical = if (is.na(x[[i]])) "NA" else "ordinary",
    "ordinary"
  )
}

# --- Comparison ---------------------------------------------------------
#
# compare(x, y, opts) returns NULL when x and y are the same, else the
# class of the first node where they differ.
#
# Leaves are compared with identical() at its strictest: num.eq = FALSE
# (bits, so -0 is not 0), single.NA = FALSE (NaN payloads count),
# attrib.as.set = FALSE (attribute order counts), ignore.bytecode = FALSE,
# ignore.environment = FALSE, ignore.srcref = FALSE, extptr.as.ref = TRUE.
# Encoding marks are compared too when opts$encoding_marks is TRUE.
#
# Environments are compared by structure, not by identity: a round trip
# makes a new environment, so identical() would always say FALSE. Two
# environments are the same when they are the same object, or when both
# are new environments with the same parent, lock state, attributes and
# bindings (by name, each locked or not, active or not, and the same
# value), and the pairing is one to one, so that sharing and cycles must
# be kept. Environments R serializes by reference (the global, base and
# empty environments, namespaces and package environments) must come back
# as the very same object.
#
# opts relaxes on purpose:
#   single_na:      NaN payloads ignored (identical(single.NA = TRUE));
#   double_tol:     finite doubles compared with that relative tolerance,
#                   and one within it of DBL_MAX may come back as Inf;
#   complex_nonfinite_tol: the same, only in complex numbers with a
#                   non-finite part;
#   attribute_order: FALSE compares attributes as a set
#                   (identical(attrib.as.set = TRUE));
#   closure_env:    FALSE ignores closures' environments;
#   formula:        TRUE lets a call to `~` without attributes come back
#                   as the formula it evaluates to (class "formula" and
#                   an ".Environment" attribute added);
#   bytecode:       FALSE ignores byte code.

strict_opts <- list(
  single_na = FALSE, double_tol = 0, complex_nonfinite_tol = 0,
  closure_env = TRUE, bytecode = TRUE, encoding_marks = TRUE, formula = FALSE,
  attribute_order = TRUE
)

# Whether two environments are the same object. Not identical(): on two
# environments that each hold themselves in an attribute, identical()
# recurses without end (pedrobtz/r-bugs#17). The generator
# no longer makes them, but the comparator should not depend on it.
same_env <- function(a, b) env_address(a) == env_address(b)

env_address <- function(e) {
  sub(" .*", "", utils::capture.output(.Internal(inspect(e, 0L, 0L)))[[1L]])
}

by_reference_env <- function(e) {
  name <- attr(e, "name")
  same_env(e, globalenv()) || same_env(e, emptyenv()) || same_env(e, baseenv()) ||
    isNamespace(e) || is.character(name) && length(name) == 1L && startsWith(name, "package:")
}

compare <- function(x, y, opts = strict_opts) {
  pairs <- new.env()
  pairs$x <- list()
  pairs$y <- list()
  compare_node(x, y, opts, pairs)
}

same_leaf <- function(x, y, opts) {
  identical(x, y,
    num.eq = FALSE, single.NA = opts$single_na,
    attrib.as.set = FALSE, ignore.bytecode = !opts$bytecode,
    ignore.environment = FALSE, ignore.srcref = FALSE, extptr.as.ref = TRUE
  )
}

same_double <- function(a, b, opts, tol) {
  if (is.na(a) || is.na(b)) {
    if (!is.na(a) || !is.na(b) || is.nan(a) != is.nan(b)) {
      return(FALSE)
    }
    return(opts$single_na || identical(writeBin(a, raw()), writeBin(b, raw())))
  }
  if (tol > 0 && (is.finite(a) || is.finite(b))) {
    if (is.finite(a) && is.finite(b)) {
      return(sign(a) == sign(b) && abs(a - b) <= tol * max(abs(a), abs(b)))
    }
    # Within tol of DBL_MAX, rounding the decimal up overflows to Inf.
    finite <- if (is.finite(a)) a else b
    return(sign(a) == sign(b) && abs(finite) * (1 + tol) >= .Machine$double.xmax)
  }
  identical(writeBin(a, raw()), writeBin(b, raw()))
}

same_element <- function(x, y, i, opts) {
  switch(typeof(x),
    double = same_double(x[[i]], y[[i]], opts, opts$double_tol),
    complex = {
      a <- x[[i]]
      b <- y[[i]]
      nonfinite <- !is.finite(Re(a)) || !is.finite(Im(a))
      tol <- if (nonfinite) max(opts$double_tol, opts$complex_nonfinite_tol) else opts$double_tol
      same_double(Re(a), Re(b), opts, tol) && same_double(Im(a), Im(b), opts, tol)
    },
    character = identical(x[[i]], y[[i]]) &&
      (!opts$encoding_marks || identical(Encoding(x[[i]]), Encoding(y[[i]]))),
    identical(x[[i]], y[[i]])
  )
}

compare_attributes <- function(x, y, opts, pairs) {
  ax <- attributes(x)
  ay <- attributes(y)
  if (!opts$attribute_order && setequal(names(ax), names(ay)) && length(ax) == length(ay)) {
    ay <- ay[names(ax)]
  }
  if (!identical(names(ax), names(ay))) {
    if (setequal(names(ax), names(ay))) {
      return("attributes: order")
    }
    return("attributes: names")
  }
  for (a in names(ax)) {
    d <- compare_node(ax[[a]], ay[[a]], opts, pairs)
    if (!is.null(d)) {
      label <- if (a %in% c("names", "dim", "dimnames", "class", "levels", "row.names")) a else "other"
      return(paste0("attribute ", label, ": ", d))
    }
  }
  NULL
}

compare_node <- function(x, y, opts, pairs) {
  tx <- typeof(x)
  if (tx != typeof(y)) {
    return(paste0("type ", tx, " -> ", typeof(y)))
  }
  if (tx %in% c("environment", "closure", "list", "expression", "pairlist", "language")) {
    d <- switch(tx,
      environment = compare_env(x, y, opts, pairs),
      closure = compare_closure(x, y, opts, pairs),
      compare_list(x, y, opts, pairs)
    )
    return(d)
  }
  if (tx %in% c("logical", "integer", "double", "complex", "character", "raw")) {
    d <- compare_attributes(x, y, opts, pairs)
    if (!is.null(d)) {
      return(d)
    }
    # Without attributes, so that nothing below dispatches on a class.
    attributes(x) <- NULL
    attributes(y) <- NULL
    if (length(x) != length(y)) {
      return(paste0(tx, ": length"))
    }
    for (i in seq_along(x)) {
      if (!same_element(x, y, i, opts)) {
        return(paste0(tx, ": ", element_class(x, i)))
      }
    }
    return(NULL)
  }
  # Symbols, primitives, NULL, byte code and the rest.
  if (same_leaf(x, y, opts)) NULL else tx
}

compare_list <- function(x, y, opts, pairs) {
  tx <- typeof(x)
  if (opts$formula && tx == "language" && identical(x[[1L]], as.name("~")) &&
      is.null(attributes(x)) && identical(names(attributes(y)), c("class", ".Environment")) &&
      identical(attr(y, "class"), "formula")) {
    attributes(y) <- NULL
  }
  d <- compare_attributes(x, y, opts, pairs)
  if (!is.null(d)) {
    return(d)
  }
  # Without attributes, so that as.list() does not dispatch on a class.
  attributes(x) <- NULL
  attributes(y) <- NULL
  lx <- as.list(x)
  ly <- as.list(y)
  if (length(lx) != length(ly)) {
    return(paste0(tx, ": length"))
  }
  if (!identical(names(lx), names(ly))) {
    return(paste0(tx, ": tags"))
  }
  if (!is.null(names(lx)) && !identical(Encoding(names(lx)), Encoding(names(ly))) && opts$encoding_marks) {
    return(paste0(tx, ": tag encoding"))
  }
  for (i in seq_along(lx)) {
    mx <- is_empty_at(lx, i)
    my <- is_empty_at(ly, i)
    if (mx || my) {
      if (mx != my) {
        return(paste0(tx, ": empty argument"))
      }
      next
    }
    d <- compare_node(lx[[i]], ly[[i]], opts, pairs)
    if (!is.null(d)) {
      return(d)
    }
  }
  NULL
}

compare_closure <- function(x, y, opts, pairs) {
  d <- compare_list(formals(x) %||% list(), formals(y) %||% list(), opts, pairs)
  if (!is.null(d)) {
    return(paste0("closure formals: ", d))
  }
  d <- compare_node(body(x), body(y), opts, pairs)
  if (!is.null(d)) {
    return(paste0("closure body: ", d))
  }
  if (opts$closure_env) {
    d <- compare_node(environment(x), environment(y), opts, pairs)
    if (!is.null(d)) {
      return(paste0("closure environment: ", d))
    }
  }
  if (opts$bytecode) {
    bx <- .Internal(bodyCode(x))
    by <- .Internal(bodyCode(y))
    if (typeof(bx) != typeof(by)) {
      return("closure: byte code")
    }
    if (typeof(bx) == "bytecode" && !identical(bx, by, ignore.bytecode = FALSE)) {
      return("closure: byte code")
    }
  }
  compare_attributes(x, y, opts, pairs)
}

compare_env <- function(x, y, opts, pairs) {
  if (same_env(x, y)) {
    return(NULL)
  }
  if (by_reference_env(x) || by_reference_env(y)) {
    return("environment: by reference")
  }
  ix <- Position(function(e) same_env(e, x), pairs$x, nomatch = 0L)
  iy <- Position(function(e) same_env(e, y), pairs$y, nomatch = 0L)
  if (ix || iy) {
    return(if (ix == iy) NULL else "environment: sharing")
  }
  pairs$x[[length(pairs$x) + 1L]] <- x
  pairs$y[[length(pairs$y) + 1L]] <- y
  if (environmentIsLocked(x) != environmentIsLocked(y)) {
    return("environment: lock")
  }
  nx <- sort(ls(x, all.names = TRUE), method = "radix")
  ny <- sort(ls(y, all.names = TRUE), method = "radix")
  if (!identical(nx, ny)) {
    return("environment: bindings")
  }
  for (n in nx) {
    if (bindingIsLocked(n, x) != bindingIsLocked(n, y)) {
      return("environment: binding lock")
    }
    ax <- bindingIsActive(n, x)
    if (ax != bindingIsActive(n, y)) {
      return("environment: active binding")
    }
    d <- if (ax) {
      compare_node(activeBindingFunction(n, x), activeBindingFunction(n, y), opts, pairs)
    } else {
      compare_node(get(n, envir = x, inherits = FALSE), get(n, envir = y, inherits = FALSE), opts, pairs)
    }
    if (!is.null(d)) {
      return(d)
    }
  }
  d <- compare_node(parent.env(x), parent.env(y), opts, pairs)
  if (!is.null(d)) {
    return(paste0("environment parent: ", d))
  }
  compare_attributes(x, y, opts, pairs)
}

# --- Localizing ---------------------------------------------------------
#
# localize(x, fails) finds the smallest part of x that fails a check on
# its own: fails(node) is TRUE when node, checked alone, fails. It looks
# at x's parts (elements, attributes, a call's arguments, a closure's
# formals and body), descends into the first that fails, and returns the
# class of the node where it stops. When no part fails alone, x itself
# is the culprit. The class names the node's kind, never its value, so a
# fingerprint says which construct broke, not only the type at the top.

syntax_heads <- c(
  "if", "for", "while", "repeat", "function", "break", "next", "(", "{",
  "[", "[[", "$", "@", "<-", "<<-", "=", "->", "~", "?", "::", ":::"
)

symbol_class <- function(s) {
  name <- as.character(s)
  if (!validUTF8(name)) {
    "invalid"
  } else if (!nzchar(name)) {
    "empty"
  } else if (name == "..." || grepl("^[.][.][0-9]+$", name)) {
    "dots"
  } else if (name %in% c("if", "else", "repeat", "while", "function", "for", "next", "break",
                         "TRUE", "FALSE", "NULL", "Inf", "NaN", "NA", "NA_integer_",
                         "NA_real_", "NA_character_", "NA_complex_", "in")) {
    "reserved"
  } else if (make.names(name) == name) {
    "syntactic"
  } else {
    "non-syntactic"
  }
}

call_class <- function(x) {
  head <- x[[1L]]
  args <- as.list(x)[-1L]
  constant <- function(test) any(vapply(seq_along(args), function(i) {
    !is_empty_at(args, i) && isTRUE(test(args[[i]]))
  }, NA))
  flags <- c(
    if (constant(is.complex)) "a complex constant",
    if (constant(function(a) is.double(a) && length(a) == 1L && double_class(a) == "subnormal")) "a subnormal constant"
  )
  # A complex or subnormal constant is the likelier cause than the call's
  # syntax, so the head is left out then: the class stays coarse.
  if (length(flags)) {
    return(paste("call with", paste(flags, collapse = " and ")))
  }
  what <- if (is.symbol(head)) {
    name <- as.character(head)
    if (name %in% syntax_heads) {
      paste0("`", name, "`")
    } else if (grepl("^%.*%$", name) || name %in% c("+", "-", "*", "/", "^", "==", "!=", "<", ">", "<=", ">=", "!", "&", "&&", "|", "||", ":")) {
      "operator"
    } else {
      paste("function", symbol_class(head))
    }
  } else {
    paste("head", typeof(head))
  }
  paste("call", what)
}

node_class <- function(x) {
  t <- typeof(x)
  cls <- switch(t,
    symbol = paste("symbol", symbol_class(x)),
    language = call_class(x),
    double = , complex = , character = , integer = , logical = {
      if (length(x) == 1L && is.null(attributes(x))) paste0(t, ": ", element_class(x, 1L)) else t
    },
    t
  )
  if (!is.null(attributes(x)) && !t %in% c("symbol")) {
    cls <- paste0(cls, ", attributes")
  }
  cls
}

parts_of <- function(x) {
  t <- typeof(x)
  parts <- list()
  attrs <- attributes(x)
  if (t %in% c("list", "expression", "pairlist")) {
    parts <- unname(as.list(unclass_safe(x)))
  } else if (t == "language") {
    parts <- unname(as.list(x))
    if (is.symbol(x[[1L]])) parts <- parts[-1L]
  } else if (t == "closure") {
    parts <- c(unname(as.list(formals(x))), list(body(x)))
  } else if (t %in% c("double", "complex", "character", "integer", "logical", "raw") &&
             (length(x) > 1L || !is.null(attrs))) {
    v <- x
    attributes(v) <- NULL
    parts <- lapply(seq_len(min(length(v), 8L)), function(i) v[i])
  }
  if (!t %in% c("symbol", "environment")) {
    parts <- c(parts, unname(attrs))
  }
  # Neither the empty argument nor NULL is a part.
  keep <- vapply(seq_along(parts), function(i) {
    !is_empty_at(parts, i) && !identical(parts[i], list(NULL))
  }, NA)
  parts[keep]
}

unclass_safe <- function(x) {
  attributes(x) <- NULL
  x
}

localize <- function(x, fails, depth = 0L) {
  failing <- function(node) isTRUE(tryCatch(fails(node), error = function(e) TRUE))
  if (depth < 20L) {
    for (p in parts_of(x)) {
      if (failing(p)) {
        return(localize(p, fails, depth + 1L))
      }
    }
  }
  # No part fails alone: an attribute may, by its name rather than its
  # value. Attributes are removed one at a time, in order, and the one
  # whose removal makes x pass is the culprit.
  if (!is.null(attributes(x)) && !is.environment(x)) {
    without <- x
    for (a in names(attributes(x))) {
      attr(without, a) <- NULL
      if (!failing(without)) {
        # The holder's type is left out, as the attribute's name is what
        # fails; but a raw vector's names fail on their own (as.raw()
        # drops them), so raw keeps its type.
        return(paste0(if (is.raw(x)) "raw: ", attribute_class(a, attr(x, a))))
      }
    }
  }
  node_class(x)
}

# The kind of an attribute, by its name; for names, by the kind of the
# names (the worst one).
attribute_class <- function(name, value) {
  if (name == "names") {
    return(paste("names", names_class(value)))
  }
  if (name %in% c("dim", "dimnames", "class", "levels", "row.names", "comment", "tsp")) {
    return(paste("attribute", name))
  }
  paste("attribute named", names_class(name))
}

names_class <- function(s) {
  if (!is.character(s)) {
    return(paste("of type", typeof(s)))
  }
  s <- s[!is.na(s)]
  if (any(!validUTF8(s))) {
    "invalid"
  } else if (any(grepl("\\\\", s, useBytes = TRUE))) {
    "with a backslash"
  } else if (any(grepl("[[:cntrl:]]", s, useBytes = TRUE)) || any(!grepl("^[[:print:]]*$", s))) {
    "non-printable"
  } else if (any(make.names(s) != s)) {
    "non-syntactic"
  } else {
    "syntactic"
  }
}

# --- Code ---------------------------------------------------------------
#
# gen_code() writes R source text from the grammar; parse_code() parses it
# without source references. Operators are combined without parentheses
# where the grammar allows, so that deparse() has to get precedence and
# associativity right; text that does not parse (a < b < c is a syntax
# error) is replaced by its fully parenthesized form, which always does.

parse_code <- function(text, all = FALSE) {
  try_parse <- function(t) tryCatch(parse(text = t, keep.source = FALSE), error = function(e) NULL)
  exprs <- try_parse(text)
  if (is.null(exprs)) {
    # A string literal can still fail, as encodeString() can write escapes
    # the parser refuses.
    exprs <- try_parse(attr(text, "safe") %||% "NULL") %||% expression(NULL)
  }
  if (all) exprs else exprs[[1L]]
}

code_identifier <- function(state) {
  name <- gen_identifier(state)
  if (!validUTF8(name)) {
    name <- "a b"
  }
  if (make.names(name) == name && !name %in% c("TRUE", "FALSE", "NULL", "if", "function")) {
    name
  } else {
    paste0("`", gsub("([`\\\\])", "\\\\\\1", name), "`")
  }
}

# A function name for a call: not a reserved word or an operator, whose
# calls are special forms (`if`(1) is parsed from backticks, but is not
# what if-syntax makes).
code_function_name <- function(state) {
  name <- code_identifier(state)
  bare <- gsub("^`|`$", "", name)
  operators <- c(
    syntax_heads, "+", "-", "*", "/", "^", "==", "!=", "<", ">", "<=", ">=", "!", "&", "&&",
    "|", "||", ":", "TRUE", "FALSE", "NULL", "NA", "Inf", "NaN", "else", "in", "->>", "**"
  )
  if (bare %in% operators || grepl("^%.*%$", bare)) "f" else name
}

# A double as a hex literal written from its bits. Decimal text
# (sprintf("%.15g")) gave each platform another value: Windows prints the
# digits wrongly (rbugs-4b) and R's parser rounds decimal text differently
# where long double is double (rbugs-4a), so the code differed before
# deparse() saw it, and Stage 9 compares platforms. A normal number's 53
# bits parse exactly from hex everywhere; zero and subnormals (whose
# exponent R 4.6.2 parses wrongly, rbugs-5) are written as 0 and 1.
code_hex <- function(x) {
  if (x == 0 || x < .Machine$double.xmin) {
    return(if (x == 0) "0" else "1")
  }
  b <- writeBin(x, raw(), size = 8L, endian = "big")
  bits <- rawToBits(rev(b)) # least significant first
  e <- sum(as.integer(bits[53:63]) * 2^(0:10)) - 1023
  hex <- paste(rev(format(rev(b)[1:7])), collapse = "")
  frac <- substring(paste0(sprintf("%x", as.integer(b[[2L]]) %% 16L), substr(hex, 3L, 14L)), 1L, 13L)
  frac <- sub("0+$", "", frac)
  paste0("0x1", if (nzchar(frac)) paste0(".", frac), "p", e)
}

code_constant <- function(state) {
  switch(pick(state, c(double = 3, hex = 1, integer = 2, complex = 1, string = 2, word = 2)),
    double = {
      x <- abs(gen_double(state))
      if (is.finite(x)) code_hex(x) else "1"
    },
    hex = code_hex(abs(int_in(state, 0L, 99999L) * 2^int_in(state, -60L, 60L))),
    integer = paste0(int_in(state, 0L, .Machine$integer.max), "L"),
    complex = paste0(int_in(state, 0L, 999L), "i"),
    string = {
      s <- gen_string(state)
      if (is.na(s) || !validUTF8(s)) "\"NA\"" else encodeString(enc2utf8(s), quote = "\"")
    },
    word = state$fdp$pick_value(c(
      "TRUE", "FALSE", "NA", "NULL", "Inf", "NaN", "NA_integer_", "NA_real_",
      "NA_character_", "NA_complex_"
    ))
  )
}

# One expression: its text, and a fully parenthesized form as the "safe"
# attribute.
gen_code <- function(state, depth) {
  leaf <- function() {
    t <- if (flip(state)) code_constant(state) else code_identifier(state)
    structure(t, safe = t)
  }
  if (depth <= 0L) {
    return(leaf())
  }
  sub <- function() gen_code(state, depth - 1L)
  # pieces[1], part 1, pieces[2], part 2, ..., pieces[n + 1].
  both <- function(pieces, ...) {
    parts <- list(...)
    join <- function(texts) paste0(c(rbind(pieces[seq_along(texts)], texts), pieces[length(pieces)]), collapse = "")
    structure(
      join(vapply(parts, as.character, "")),
      safe = join(vapply(parts, function(p) paste0("(", attr(p, "safe"), ")"), ""))
    )
  }
  args <- function() {
    n <- int_in(state, 0L, 3L)
    out <- lapply(seq_len(n), function(i) {
      a <- switch(pick(state, c(plain = 4, tagged = 2, empty = 1)),
        plain = {
          v <- sub()
          structure(as.character(v), safe = paste0("(", attr(v, "safe"), ")"))
        },
        tagged = {
          v <- sub()
          tag <- code_identifier(state)
          structure(paste(tag, "=", v), safe = paste(tag, "=", paste0("(", attr(v, "safe"), ")")))
        },
        empty = structure("", safe = "")
      )
      a
    })
    structure(paste(unlist(out), collapse = ", "),
      safe = paste(vapply(out, function(a) attr(a, "safe"), ""), collapse = ", ")
    )
  }
  formals_code <- function() {
    n <- int_in(state, 0L, 3L)
    names <- unique(vapply(seq_len(n), function(i) code_identifier(state), ""))
    parts <- vapply(names, function(nm) {
      if (flip(state)) nm else paste(nm, "=", paste0("(", attr(sub(), "safe"), ")"))
    }, "")
    paste(parts, collapse = ", ")
  }
  form <- pick(state, c(
    leaf = 2, call = 3, unary = 2, binary = 4, index = 2, dollar = 1, if_ = 1, if_else = 1,
    for_ = 1, while_ = 1, repeat_ = 1, jump = 1, braces = 1, paren = 1, fun = 1, lambda = 1,
    namespace = 1, formula = 1, pipe = 1, right_assign = 1
  ))
  switch(form,
    leaf = leaf(),
    call = {
      a <- args()
      head <- if (flip(state)) code_function_name(state) else paste0("(", attr(sub(), "safe"), ")")
      structure(sprintf("%s(%s)", head, a), safe = sprintf("%s(%s)", head, attr(a, "safe")))
    },
    unary = both(c(state$fdp$pick_value(c("-", "+", "!", "~", "?")), ""), sub()),
    binary = both(
      c("", paste0(" ", state$fdp$pick_value(c(
        "+", "-", "*", "/", "^", "==", "!=", "<", ">", "<=", ">=", "&", "&&", "|", "||",
        ":", "%in%", "%%", "%/%", "%o%", "~", "?", "<-", "<<-", "=", "**", "->", "->>"
      )), " "), ""),
      sub(), sub()
    ),
    index = {
      a <- args()
      x <- sub()
      brackets <- if (flip(state)) c("[", "]") else c("[[", "]]")
      structure(paste0(x, brackets[1], a, brackets[2]),
        safe = paste0("(", attr(x, "safe"), ")", brackets[1], attr(a, "safe"), brackets[2])
      )
    },
    dollar = {
      x <- sub()
      op <- if (flip(state)) "$" else "@"
      name <- code_identifier(state)
      structure(paste0(x, op, name), safe = paste0("(", attr(x, "safe"), ")", op, name))
    },
    if_ = both(c("if (", ") ", ""), sub(), sub()),
    if_else = both(c("if (", ") ", " else ", ""), sub(), sub(), sub()),
    for_ = {
      v <- code_identifier(state)
      both(c(paste0("for (", v, " in "), ") ", ""), sub(), sub())
    },
    while_ = both(c("while (", ") ", ""), sub(), sub()),
    repeat_ = both(c("repeat ", ""), sub()),
    jump = structure(state$fdp$pick_value(c("break", "next")), safe = "NULL"),
    braces = {
      n <- int_in(state, 0L, 3L)
      parts <- lapply(seq_len(n), function(i) sub())
      structure(paste0("{", paste(unlist(parts), collapse = "; "), "}"),
        safe = paste0("{", paste(vapply(parts, function(p) attr(p, "safe"), ""), collapse = "; "), "}")
      )
    },
    paren = both(c("(", ")"), sub()),
    fun = {
      f <- formals_code()
      both(c(paste0("function(", f, ") "), ""), sub())
    },
    lambda = {
      f <- formals_code()
      both(c(paste0("\\(", f, ") "), ""), sub())
    },
    namespace = {
      a <- code_identifier(state)
      b <- code_identifier(state)
      t <- paste0(a, if (flip(state)) "::" else ":::", b)
      structure(t, safe = t)
    },
    formula = both(c("~ ", ""), sub()),
    pipe = {
      f <- code_function_name(state)
      v <- sub()
      structure(paste0(v, " |> ", f, "()"), safe = paste0(f, "((", attr(v, "safe"), "))"))
    },
    right_assign = {
      v <- code_identifier(state)
      both(c("", paste0(" -> ", v)), sub())
    }
  )
}

gen_code_closure <- function(state, depth) {
  code <- parse_code(gen_code_function(state, depth))
  # function(a) b ? c parses as a call to `?`; only a function is wanted.
  f <- if (is.call(code) && identical(code[[1L]], as.name("function"))) eval(code, baseenv()) else function() NULL
  environment(f) <- globalenv()
  f
}

gen_code_function <- function(state, depth) {
  n <- int_in(state, 0L, 3L)
  names <- unique(vapply(seq_len(n), function(i) code_identifier(state), ""))
  parts <- vapply(names, function(nm) {
    if (flip(state)) nm else paste(nm, "=", paste0("(", attr(gen_code(state, depth - 1L), "safe"), ")"))
  }, "")
  body <- gen_code(state, depth - 1L)
  text <- paste0("function(", paste(parts, collapse = ", "), ") ", body)
  structure(text, safe = paste0("function(", paste(parts, collapse = ", "), ") (", attr(body, "safe"), ")"))
}
