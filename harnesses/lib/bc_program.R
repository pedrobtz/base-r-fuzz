# Shared by compiler_eval and its .gen.R: decode bytes into a small R
# program, render it as R code, and shrink it.
#
# Not a harness: scripts/run.R and the CI loop only pick up
# harnesses/*.R, not harnesses/lib/.
#
# A program is a tree of plain lists, not R code, so that it can be
# shrunk without breaking the loops' bounds:
#   - expressions: list(t = "const", v = <value>), list(t = "var", n =),
#     list(t = "call", f = <name>, args = <list of expressions, named or
#     not>), list(t = "if", cond, yes, no), list(t = "switch", on, cases,
#     names), list(t = "block", stmts, last);
#   - statements: assign (to a variable, x[i], x[[i]], x$a, names(x)[i],
#     x[[i]][j], attr(x, "k"), names(x), length(x), with <-, = or <<-),
#     if, for, while, repeat, break and next (inside loops only), an
#     expression on its own, and return.
# render_closure() and render_toplevel() turn it into R code. Constants
# are put into the code as objects, not text, so -0, NaN with either
# sign and every NA kind reach the compiler as they are.
#
# Bounds: every loop runs at most three or four times (while and repeat
# count with a variable of their own, k1 to k4, that statements never
# assign; for runs over a short vector), vectors grow only by c(), rep()
# with small counts and seq_len() of a small count, and an index that is
# assigned to is a small constant, so no program allocates much or runs
# long.
#
# -0 and -NaN are made from their bits, never written as constants in
# this file: R's byte compiler folds c(0, -0) to c(0, 0) (pedrobtz/r-bugs#29),
# and the JIT compiles this decoder.

bc_from_bits <- function(hex) {
  bytes <- as.raw(strtoi(substring(hex, seq(1L, 15L, 2L), seq(2L, 16L, 2L)), 16L))
  readBin(bytes, "double", size = 8L, endian = "big")
}

bc_constants <- local({
  neg_zero <- bc_from_bits("8000000000000000")
  pos_nan <- bc_from_bits("7ff8000000000000")
  neg_nan <- bc_from_bits("fff8000000000000")
  utf8 <- "\u00e9t\u00e9"
  list(
    # doubles
    # Decimal constants that are not dyadic come from their bits: R's
    # parser rounds them differently by platform (rbugs-4a, rbugs-7),
    # and Stage 9 compares the platforms' results.
    0, neg_zero, 1, -1, 0.5, 2, 3, -2.5, bc_from_bits("3fb999999999999a"), 1 / 3,
    bc_from_bits("7fe1ccf385ebc8a0"), -bc_from_bits("7fe1ccf385ebc8a0"), bc_from_bits("01a56e1fc2f8f359"),
    bc_from_bits("0000000000000001"), bc_from_bits("0010000000000000"), 2^53, 2^53 + 2,
    .Machine$double.eps, NA_real_, pos_nan, neg_nan, Inf, -Inf,
    # integers
    0L, 1L, -1L, 2L, 3L, NA_integer_, .Machine$integer.max,
    -.Machine$integer.max, 46341L, 65536L,
    # logicals
    TRUE, FALSE, NA,
    # complex
    1i, 2 + 3i, complex(real = neg_zero, imaginary = 0),
    complex(real = 0, imaginary = neg_zero), NA_complex_,
    complex(real = NA_real_, imaginary = 0), complex(real = pos_nan, imaginary = 1),
    complex(real = Inf, imaginary = 0),
    # strings
    "a", "b", "", NA_character_, "1", "1e3", "-0", "TRUE", "NaN", "x y",
    "a\\b\"c\n\t", utf8,
    # short vectors and other values
    c(1, NA, neg_zero), c(0, neg_zero), c(pos_nan, neg_nan), 1:3, c(a = 1, b = 2),
    c(TRUE, NA, FALSE), c("a", "b", NA), c(1L, NA, 3L), integer(0), numeric(0),
    character(0), logical(0), NULL, list(1, "a"), list(a = 1, b = list(2)),
    factor(c("a", "b", "a")), matrix(1:4, 2L), structure(1:2, class = "foo"),
    as.raw(c(0, 255))
  )
})

bc_numbers <- Filter(function(v) is.numeric(v) && length(v) == 1L, bc_constants)

# Indices that may be assigned to: small, so x[i] <- v never allocates much.
bc_write_indices <- list(1L, 2L, 3, 0, -1, 1.5, NA, NA_integer_, "a", "b", "", TRUE, FALSE, c(1, 3), 4L, -2L)
# Indices for reading: those, and some that are out of range.
bc_read_indices <- c(bc_write_indices, list(1e10, -1e10, 2^31, NA_character_, c(-1, 1), c(TRUE, FALSE), 0L))
bc_small_counts <- list(0L, 1L, 2L, 3L, 2, 1.5, -1L, NA_integer_)

bc_locals <- c("v1", "v2", "v3", "o1")
bc_outers <- c("o1", "o2")

bc_math1 <- c(
  "floor", "ceiling", "sign", "sqrt", "exp", "expm1", "log1p", "cos", "sin", "tan",
  "acos", "asin", "atan", "cosh", "sinh", "tanh", "acosh", "asinh", "atanh",
  "lgamma", "gamma", "digamma", "trigamma", "cospi", "sinpi", "tanpi", "abs",
  "trunc", "log", "log2", "log10", "Re", "Im", "Mod", "Arg", "Conj", "cumsum",
  "cumprod", "cummax", "cummin", "is.na", "is.nan", "is.finite", "is.infinite",
  "anyNA", "length", "is.null", "is.numeric", "is.character", "is.logical",
  "is.double", "is.integer", "is.complex", "is.list", "is.vector", "is.atomic",
  "is.function", "is.object", "as.integer", "as.double", "as.numeric",
  "as.character", "as.logical", "as.complex", "names", "nchar", "which.max",
  "which.min", "typeof", "unclass", "class", "oldClass", "all", "any", "invisible",
  "(", "seq_along", "xtfrm", "rev", "list", "nzchar", "enc2utf8", "dim", "attributes"
)
bc_math2 <- c("round", "signif", "log", "atan2", "identical", "match", "choose", "beta", "lbeta", "lchoose", "inherits")
bc_arith <- c("+", "-", "*", "/", "^", "%%", "%/%")
bc_compare <- c("==", "!=", "<", ">", "<=", ">=")
bc_summary <- c("sum", "prod", "max", "min", "range", "c", "list")

# --- Decoding -----------------------------------------------------------

bc_pick <- function(st, weights) {
  r <- st$fdp$consume_int_in_range(0L, as.integer(sum(weights)) - 1L)
  names(weights)[findInterval(r, cumsum(weights)) + 1L]
}
bc_int <- function(st, lo, hi) st$fdp$consume_int_in_range(lo, hi)
bc_one <- function(st, x) x[[bc_int(st, 1L, length(x))]]

# Numbers two times in three: most operators want them.
bc_const <- function(st) {
  pool <- if (bc_int(st, 0L, 2L)) bc_numbers else bc_constants
  list(t = "const", v = bc_one(st, pool))
}

bc_var <- function(st) {
  names <- c(bc_locals, "x", "y", bc_outers, st$loopvars)
  list(t = "var", n = bc_one(st, names))
}

bc_expr <- function(st, depth) {
  if (depth <= 0L) {
    return(if (bc_int(st, 0L, 1L) == 0L) bc_const(st) else bc_var(st))
  }
  kind <- bc_pick(st, c(
    const = 4, var = 4, arith = 4, compare = 2, logic = 1, andor = 1, unary = 2,
    math1 = 4, math2 = 2, summary = 2, rep = 1, seq = 1, index = 3, index2 = 1,
    dollar = 1, `if` = 1, switch = 1, block = 1, attr = 1, vector = 1
  ))
  sub <- function() bc_expr(st, depth - 1L)
  idx <- function() {
    if (bc_int(st, 0L, 2L) == 0L) sub() else list(t = "const", v = bc_one(st, bc_read_indices))
  }
  small <- function() list(t = "const", v = bc_one(st, bc_small_counts))
  switch(kind,
    const = bc_const(st),
    var = bc_var(st),
    arith = list(t = "call", f = bc_one(st, bc_arith), args = list(sub(), sub())),
    compare = list(t = "call", f = bc_one(st, bc_compare), args = list(sub(), sub())),
    logic = list(t = "call", f = bc_one(st, c("&", "|")), args = list(sub(), sub())),
    andor = list(t = "call", f = bc_one(st, c("&&", "||")), args = list(sub(), sub())),
    unary = list(t = "call", f = bc_one(st, c("-", "+", "!")), args = list(sub())),
    math1 = list(t = "call", f = bc_one(st, bc_math1), args = list(sub())),
    math2 = {
      f <- bc_one(st, bc_math2)
      second <- switch(f,
        round = ,
        signif = small(),
        inherits = list(t = "const", v = bc_one(st, list("numeric", "foo", "factor", "integer"))),
        sub()
      )
      list(t = "call", f = f, args = list(sub(), second))
    },
    summary = {
      n <- bc_int(st, 0L, 3L)
      args <- lapply(seq_len(n), function(i) sub())
      if (n && bc_int(st, 0L, 3L) == 0L) {
        names(args) <- c("a", "", "na.rm")[seq_len(n)]
      }
      list(t = "call", f = bc_one(st, bc_summary), args = args)
    },
    rep = list(t = "call", f = bc_one(st, c("rep", "rep_len", "rep.int")), args = list(sub(), small())),
    seq = {
      f <- bc_one(st, c("seq_len", ":", "vector"))
      args <- switch(f,
        seq_len = list(small()),
        `:` = list(small(), small()),
        vector = list(list(t = "const", v = bc_one(st, list("list", "numeric", "character", "logical"))), small())
      )
      list(t = "call", f = f, args = args)
    },
    index = list(t = "call", f = bc_one(st, c("[", "[[")), args = list(sub(), idx())),
    index2 = list(t = "call", f = bc_one(st, c("[", "[[")), args = list(sub(), idx(), idx())),
    dollar = list(t = "call", f = "$", args = list(sub(), list(t = "sym", n = bc_one(st, c("a", "b"))))),
    `if` = list(t = "if", cond = sub(), yes = sub(), no = if (bc_int(st, 0L, 2L)) sub()),
    switch = {
      n <- bc_int(st, 0L, 3L)
      cases <- lapply(seq_len(n), function(i) if (bc_int(st, 0L, 3L) == 0L) NULL else sub())
      nms <- vapply(seq_len(n), function(i) bc_one(st, c("a", "b", "", "1")), "")
      list(t = "switch", on = sub(), cases = cases, names = nms)
    },
    block = list(t = "block", stmts = bc_stmts(st, depth - 1L, 2L), last = sub()),
    attr = list(t = "call", f = "attr", args = list(sub(), list(t = "const", v = bc_one(st, list("names", "k", "class", "dim"))))),
    vector = list(t = "call", f = bc_one(st, c("is.na", "length", "names", "c")), args = list(bc_var(st)))
  )
}

bc_target <- function(st) {
  n <- bc_one(st, bc_locals)
  widx <- function() list(t = "const", v = bc_one(st, bc_write_indices))
  kind <- bc_pick(st, c(var = 6, index = 3, index2 = 2, dollar = 1, names_index = 1, nested = 1, attr = 1, names = 1, length = 1))
  switch(kind,
    var = list(kind = "var", n = n),
    index = list(kind = "index", f = "[", n = n, idx = widx()),
    index2 = list(kind = "index", f = "[[", n = n, idx = widx()),
    dollar = list(kind = "dollar", n = n, field = bc_one(st, c("a", "b"))),
    names_index = list(kind = "names_index", n = n, idx = widx()),
    nested = list(kind = "nested", n = n, idx = widx(), idx2 = widx()),
    attr = list(kind = "attr", n = n, key = bc_one(st, c("k", "names", "class"))),
    names = list(kind = "names", n = n),
    length = list(kind = "length", n = n, len = list(t = "const", v = bc_one(st, list(0L, 1L, 2L, 4L, 0.5, NA_integer_))))
  )
}

bc_stmt <- function(st, depth) {
  in_loop <- st$loop_depth > 0L
  kind <- bc_pick(st, c(
    assign = 8, super = if (st$closure) 1 else 0, expr = 1,
    `if` = if (depth > 0L) 2 else 0,
    `for` = if (depth > 0L) 2 else 0,
    `while` = if (depth > 0L && st$counters < 4L) 1 else 0,
    `repeat` = if (depth > 0L && st$counters < 4L) 1 else 0,
    jump = if (in_loop) 1 else 0,
    `return` = if (st$closure) 1 else 0
  ))
  edepth <- min(depth + 1L, 3L)
  switch(kind,
    assign = {
      tgt <- bc_target(st)
      list(t = "assign", target = tgt, value = bc_expr(st, edepth), op = bc_one(st, c("<-", "<-", "<-", "=")))
    },
    super = {
      tgt <- bc_target(st)
      tgt$n <- bc_one(st, bc_outers)
      list(t = "assign", target = tgt, value = bc_expr(st, edepth), op = "<<-")
    },
    expr = list(t = "expr", e = bc_expr(st, edepth)),
    `if` = list(
      t = "sif", cond = bc_expr(st, edepth), yes = bc_stmts(st, depth - 1L, 3L),
      no = if (bc_int(st, 0L, 1L)) bc_stmts(st, depth - 1L, 3L)
    ),
    `for` = {
      var <- paste0("i", length(st$loopvars) + 1L)
      seq <- switch(bc_pick(st, c(seq_len = 2, expr = 2, var = 1)),
        seq_len = list(t = "call", f = "seq_len", args = list(list(t = "const", v = bc_one(st, list(0L, 1L, 2L, 3L, 3))))),
        expr = bc_expr(st, 1L),
        var = bc_var(st)
      )
      st$loopvars <- c(st$loopvars, var)
      st$loop_depth <- st$loop_depth + 1L
      body <- bc_stmts(st, depth - 1L, 3L)
      st$loop_depth <- st$loop_depth - 1L
      list(t = "for", var = var, seq = seq, body = body)
    },
    `while` = ,
    `repeat` = {
      st$counters <- st$counters + 1L
      counter <- paste0("k", st$counters)
      st$loop_depth <- st$loop_depth + 1L
      body <- bc_stmts(st, depth - 1L, 3L)
      st$loop_depth <- st$loop_depth - 1L
      list(t = kind, counter = counter, body = body)
    },
    jump = list(t = "jump", cond = bc_expr(st, 1L), what = bc_one(st, c("break", "next"))),
    `return` = list(t = "return", e = bc_expr(st, edepth))
  )
}

bc_stmts <- function(st, depth, max_n) {
  lapply(seq_len(bc_int(st, 0L, max_n)), function(i) bc_stmt(st, depth))
}

# decode_program(bytes): a program, its arguments and the values its
# enclosing environment starts with.
decode_program <- function(bytes) {
  st <- new.env()
  st$fdp <- zufuzz::fuzzed_data_provider(bytes)
  st$loopvars <- character()
  st$loop_depth <- 0L
  st$counters <- 0L
  st$closure <- TRUE
  shape <- bc_pick(st, c(two = 4, default = 1, missing = 1))
  x <- bc_const(st)
  y <- bc_const(st)
  outer <- list(o1 = bc_const(st)$v, o2 = bc_const(st)$v)
  default <- if (shape == "default") bc_expr(st, 1L)
  # The locals start with a value, so that the statements after them do
  # not all stop at "object not found". Shrinking may drop these too.
  init <- lapply(bc_locals[1:3], function(n) {
    list(t = "assign", target = list(kind = "var", n = n), value = bc_const(st), op = "<-")
  })
  body <- c(init, bc_stmts(st, 2L, 5L))
  last <- bc_expr(st, 3L)
  list(
    shape = shape, x = x$v, y = y$v, default = default, outer = outer,
    body = body, last = last
  )
}

# --- Rendering ----------------------------------------------------------

bc_block <- function(stmts) as.call(c(list(as.name("{")), stmts))

render_expr <- function(e) {
  switch(e$t,
    const = e$v,
    var = as.name(e$n),
    sym = as.name(e$n),
    call = as.call(c(list(as.name(e$f)), lapply(e$args, render_expr))),
    `if` = if (is.null(e$no)) {
      call("if", render_expr(e$cond), render_expr(e$yes))
    } else {
      call("if", render_expr(e$cond), render_expr(e$yes), render_expr(e$no))
    },
    switch = {
      cases <- lapply(e$cases, function(c) if (is.null(c)) quote(expr = ) else render_expr(c))
      names(cases) <- e$names
      as.call(c(list(as.name("switch"), render_expr(e$on)), cases))
    },
    block = bc_block(c(lapply(e$stmts, render_stmt), list(render_expr(e$last))))
  )
}

render_target <- function(tg) {
  v <- as.name(tg$n)
  switch(tg$kind,
    var = v,
    index = call(tg$f, v, render_expr(tg$idx)),
    dollar = call("$", v, as.name(tg$field)),
    names_index = call("[", call("names", v), render_expr(tg$idx)),
    nested = call("[", call("[[", v, render_expr(tg$idx)), render_expr(tg$idx2)),
    attr = call("attr", v, tg$key),
    names = call("names", v),
    length = call("length", v)
  )
}

render_stmt <- function(s) {
  switch(s$t,
    assign = {
      value <- if (s$target$kind == "length") render_expr(s$target$len) else render_expr(s$value)
      call(s$op, render_target(s$target), value)
    },
    expr = render_expr(s$e),
    sif = if (is.null(s$no)) {
      call("if", render_expr(s$cond), bc_block(lapply(s$yes, render_stmt)))
    } else {
      call("if", render_expr(s$cond), bc_block(lapply(s$yes, render_stmt)), bc_block(lapply(s$no, render_stmt)))
    },
    `for` = call("for", as.name(s$var), render_expr(s$seq), bc_block(lapply(s$body, render_stmt))),
    `while` = {
      k <- as.name(s$counter)
      bc_block(list(
        call("<-", k, 0L),
        call("while", call("<", k, 3L), bc_block(c(list(call("<-", k, call("+", k, 1L))), lapply(s$body, render_stmt))))
      ))
    },
    `repeat` = {
      k <- as.name(s$counter)
      bc_block(list(
        call("<-", k, 0L),
        call("repeat", bc_block(c(
          list(call("<-", k, call("+", k, 1L)), call("if", call(">", k, 3L), quote(break))),
          lapply(s$body, render_stmt)
        )))
      ))
    },
    jump = call("if", render_expr(s$cond), if (s$what == "break") quote(break) else quote(`next`)),
    `return` = call("return", render_expr(s$e))
  )
}

# Variables the snapshots look at: every name a program can bind (x and
# y are only read, and reading them would force their promises).
bc_snapshot_names <- c(bc_locals, "o2", paste0("i", 1:12), paste0("k", 1:4))

# The closure: function(x, y) { on.exit(.snap(environment())); body; last }.
# .snap() lives in the enclosing environment and records the local
# variables when the call ends, by error or not.
render_closure <- function(p) {
  formals <- alist(x = , y = )
  if (!is.null(p$default)) formals$y <- render_expr(p$default)
  body <- bc_block(c(
    list(quote(on.exit(.snap(environment())))),
    lapply(p$body, render_stmt), list(render_expr(p$last))
  ))
  f <- function() NULL
  formals(f) <- formals
  body(f) <- body
  environment(f) <- baseenv()
  f
}

# The same program at top level, as one { } evaluated in an environment
# that holds x and y. NULL when it has a return(), which needs a function.
render_toplevel <- function(p) {
  if (bc_has(p, function(n) identical(n$t, "return"))) {
    return(NULL)
  }
  bc_block(c(lapply(p$body, render_stmt), list(render_expr(p$last))))
}

# --- Walking and shrinking -----------------------------------------------

bc_is_node <- function(x) is.list(x) && !is.null(x$t) && is.character(x$t) && length(x$t) == 1L && is.null(attr(x, "class"))

# Whether any node satisfies pred.
bc_has <- function(x, pred) {
  if (!is.list(x)) {
    return(FALSE)
  }
  if (bc_is_node(x) && pred(x)) {
    return(TRUE)
  }
  if (bc_is_node(x) && identical(x$t, "const")) {
    return(FALSE)
  }
  for (el in x) if (bc_has(el, pred)) {
    return(TRUE)
  }
  FALSE
}

# Every program one step smaller than p: a statement dropped, an
# expression replaced by one of its subexpressions or by the constant 1.
# Paths are index vectors into the program list.
bc_paths <- function(x, path = integer()) {
  if (!is.list(x) || (bc_is_node(x) && identical(x$t, "const"))) {
    return(list())
  }
  out <- list()
  for (i in seq_along(x)) {
    if (is.list(x[[i]])) out <- c(out, list(c(path, i)), bc_paths(x[[i]], c(path, i)))
  }
  out
}

bc_get <- function(p, path) {
  for (i in path) p <- p[[i]]
  p
}

bc_set <- function(p, path, value) {
  if (!length(path)) {
    return(value)
  }
  i <- path[[1L]]
  p[[i]] <- bc_set(p[[i]], path[-1L], value)
  p
}

bc_is_expr <- function(x) bc_is_node(x) && x$t %in% c("const", "var", "sym", "call", "if", "switch", "block")

bc_candidates <- function(p) {
  out <- list()
  if (!identical(p$shape, "two")) {
    q <- p
    q$shape <- "two"
    q["default"] <- list(NULL)
    out <- list(q)
  }
  roots <- which(names(p) %in% c("body", "last", "default") & !vapply(p, is.null, NA))
  paths <- do.call(c, lapply(roots, function(i) c(list(i), bc_paths(p[[i]], i))))
  for (path in paths) {
    node <- bc_get(p, path)
    if (bc_is_node(node) && !bc_is_expr(node)) {
      # A statement: drop it from its list.
      parent <- bc_get(p, path[-length(path)])
      if (is.list(parent) && !bc_is_node(parent)) {
        i <- path[[length(path)]]
        splice <- function(inner) c(parent[seq_len(i - 1L)], inner, parent[-seq_len(i)])
        out <- c(out, list(bc_set(p, path[-length(path)], parent[-i])))
        # Or replace it by the statements inside it.
        inners <- switch(node$t,
          sif = list(node$yes, node$no, list(list(t = "expr", e = node$cond))),
          `for` = list(node$body, list(list(t = "expr", e = node$seq))),
          `while` = ,
          `repeat` = list(node$body),
          jump = list(list(list(t = "expr", e = node$cond))),
          assign = list(list(list(t = "expr", e = node$value))),
          list()
        )
        for (inner in Filter(Negate(is.null), inners)) {
          out <- c(out, list(bc_set(p, path[-length(path)], splice(inner))))
        }
      }
    } else if (bc_is_expr(node) && !identical(node$t, "sym")) {
      subs <- Filter(bc_is_expr, switch(node$t,
        call = node$args,
        `if` = list(node$cond, node$yes, node$no),
        switch = c(list(node$on), node$cases),
        block = list(node$last),
        list()
      ))
      for (s in subs) out <- c(out, list(bc_set(p, path, s)))
      if (!identical(node$t, "const")) {
        out <- c(out, list(bc_set(p, path, list(t = "const", v = 1))))
      }
    }
  }
  out
}

# Shrinks p while still_fails(p) holds, trying at most budget programs.
bc_shrink <- function(p, still_fails, budget = 150L) {
  tried <- 0L
  repeat {
    improved <- FALSE
    for (q in bc_candidates(p)) {
      if (tried >= budget) {
        return(p)
      }
      tried <- tried + 1L
      if (isTRUE(still_fails(q))) {
        p <- q
        improved <- TRUE
        break
      }
    }
    if (!improved) {
      return(p)
    }
  }
}

# The functions a program calls and the special forms it uses, sorted:
# the fingerprint's class.
bc_constructs <- function(p) {
  out <- character()
  walk <- function(x) {
    if (!is.list(x)) {
      return()
    }
    if (bc_is_node(x)) {
      out <<- c(out, switch(x$t,
        call = x$f,
        `if` = "if",
        switch = "switch",
        block = "{",
        sif = "if",
        assign = paste0(x$op, " ", x$target$kind),
        `for` = "for",
        `while` = "while",
        `repeat` = "repeat",
        jump = x$what,
        `return` = "return",
        NULL
      ))
      if (identical(x$t, "const")) {
        return()
      }
    }
    for (el in x) walk(el)
  }
  walk(p$body)
  walk(p$last)
  walk(p$default)
  if (!identical(p$shape, "two")) out <- c(out, paste("argument", p$shape))
  sort(unique(out), method = "radix")
}

# Whether a constant holds a zero or a NaN, which R's constant pool can
# merge with another of the other sign (pedrobtz/r-bugs#29).
bc_signed <- function(v) {
  parts <- if (is.complex(v)) c(Re(v), Im(v)) else if (is.double(v)) unclass(v) else numeric()
  any(is.nan(parts) | (!is.na(parts) & parts == 0))
}

# Replaces every constant that holds a zero or a NaN with a variable
# .c<n> bound in the enclosing environment, so the compiler can neither
# fold nor pool them.
bc_unconstify <- function(p) {
  values <- list()
  walk <- function(x) {
    if (!is.list(x)) {
      return(x)
    }
    if (bc_is_node(x) && identical(x$t, "const")) {
      if (!bc_signed(x$v)) {
        return(x)
      }
      values[[length(values) + 1L]] <<- list(x$v)
      return(list(t = "var", n = paste0(".c", length(values))))
    }
    for (i in seq_along(x)) {
      if (is.list(x[[i]])) x[i] <- list(walk(x[[i]]))
    }
    x
  }
  p$body <- walk(p$body)
  p$last <- walk(p$last)
  if (!is.null(p$default)) p$default <- walk(p$default)
  p$hidden <- lapply(values, `[[`, 1L)
  names(p$hidden) <- sprintf(".c%d", seq_along(values))
  p
}
