# Target: R's byte code compiler. A generated program must behave the
# same interpreted and compiled:
#   - as a closure, through compiler::cmpfun() at each optimize level 0
#     to 3, and through the JIT (enableJIT(3), which compiles a closure
#     before its second call: ?compile, "If level is 2, then some small
#     closures are also compiled before their second use");
#   - at top level, as one { } through compiler::compile() at optimize
#     levels 0 to 3 and eval().
# Each is run twice, with fresh variables, so code that changed one of
# its own constants shows up on the second run.
#
# Oracle: the interpreter, with the JIT off (enableJIT(0) below, which
# applies to the whole process). For each run the two must give
#   - the same value, by identical() at its strictest: bitwise for
#     doubles (num.eq = FALSE, so -0 is not 0) and attributes in order,
#     but any NaN for any NaN (see below);
#   - the same visibility (withVisible());
#   - the same warnings, in order, by class and message;
#   - the same error, by class and message, or none;
#   - the same local variables when the call ends (a closure records them
#     from on.exit()), and the same variables in the enclosing
#     environment, which <<- assigns.
# The programs come from harnesses/lib/bc_program.R: constants of every
# kind (-0, NA of each type, NaN of either sign, Inf, extremes, integer
# limits, complex, strings with escapes, short vectors, NULL, lists,
# factors, a matrix), the operators and functions the compiler inlines or
# folds (compiler:::inlineHandlers, compiler:::foldFuns: arithmetic,
# comparison, logic, &&, ||, the math1 group, [, [[, $, c, length, is.*,
# as.*, sum, rep, seq_len, switch, if, for, while, repeat, break, next,
# return), and assignments to x, x[i], x[[i]], x$a, names(x)[i],
# x[[i]][j], attr(x, "k"), names(x) and length(x), with <-, = and <<-.
#
# Left out, as documented:
#   - condition calls: conditionCall() of a warning or error is not
#     compared, only its class and message. ?conditions: the call is "the
#     call (or NULL) that was being evaluated when the condition was
#     signalled", and compiled code evaluates different calls (inlined
#     functions make no call of their own), as traceback() and sys.call()
#     show; ?compile promises nothing about them.
#   - NA against NaN: ?Arithmetic, "Computations involving NaN will
#     return NaN or perhaps NA: which of those two is not guaranteed and
#     may depend on the R platform (since compilers may re-order
#     computations)", and ?NA, "Numerical computations using NA will
#     normally result in NA: a possible exception is where NaN is also
#     involved, in which case either might result". So which NaN comes
#     out is not promised: a double (or a part of a complex) that is a NaN
#     on both sides is not a difference, whatever its payload or sign.
#     log(-2.5, NaN) gives a NaN of one sign interpreted and of the other
#     compiled. This also hides the c(NaN, -NaN) half of
#     pedrobtz/r-bugs#29; its -0 half is still checked.
#   - the first class of a missing argument's error: R 4.5.0's NEWS,
#     "get(nam, env) now signals a classed error, "getMissingError", as
#     "subclass" of "missingArgError" where the latter is used also in
#     similar situations, e.g., f <- function(x) exp(x); try(f())". The
#     interpreter signals it as "evalError", byte code as "getvarError",
#     and R's own tests/reg-tests-1e.R expects exactly that (is.evalErr(e4)
#     for f <- function(arg) is.factor(arg) interpreted, is.getvarErr(e4c)
#     for it compiled). The rest of the class and the message must agree.
#   - srcrefs: the programs are built as calls, never parsed, so they
#     have none.
#
# A difference that goes away when every constant holding a zero or a
# NaN is moved into a variable of the enclosing environment
# (bc_unconstify(): nothing left to pool) is the compiler's constant pool
# merging -0 with 0 (pedrobtz/r-bugs#29). Its class is "constant pool",
# whatever it led to: 1 %/% -0 is -Inf.
#
# Stage 9 (platforms compared, scripts/compare.R): the interpreter's
# results are compared between platforms. The constant pool
# (harnesses/lib/bc_program.R) builds its non-dyadic decimal constants
# from their bits: R's parser rounds 1e308, 1e-300 and DBL_MIN wrongly
# where long double is double (rbugs-4a), so the source text gave each
# platform other constants and every program using them differed.
#
# Messages are compared with ASCII quotes: ?sQuote leaves the quotation
# marks to the locale (Windows writes '+' where Unix writes \u2018+\u2019).
# A program whose %% lost all accuracy (R's warning) is marked documented:
# ?Arithmetic says %% results "may be platform-dependent". So is one that
# calls a <math.h> function (C11 5.2.4.2.2p6: their accuracy is
# implementation-defined; Windows x64's asinh(1) is 1 ulp off).
#
# Every check runs on every input. Each failing check gives one line,
# "<mode>: <run>: <aspect>: <kind>: <class>": the mode (cmpfun O2,
# compile O0, jit, ...), the run (first or second), the aspect (value,
# visible, warnings, error, locals, enclosing, or compile when the
# compiler itself failed), the kind of difference (zero sign, length,
# type, ...) and the class: the main construct of the program after
# shrinking it to the smallest one bc_shrink() finds that still fails
# that way (class_priority below), with "argument missing" or
# "argument default" when the call needs one. Never the value.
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
  lib <- file.path(dirname(sub("^--file=", "", file_arg[1L])), "lib", "bc_program.R")
  if (!file.exists(lib)) lib <- file.path("harnesses", "lib", "bc_program.R")
  sys.source(lib, envir = globalenv())
})

invisible(compiler::enableJIT(0L))

# --- Running ------------------------------------------------------------

# Fresh bindings in the enclosing environment, in place: the closure keeps
# the environment it was compiled against.
reset_outer <- function(outer, p) {
  rm(list = ls(outer, all.names = TRUE), envir = outer)
  for (n in names(p$outer)) assign(n, p$outer[[n]], envir = outer)
  for (n in names(p$hidden)) assign(n, p$hidden[[n]], envir = outer)
  sink <- new.env(parent = emptyenv())
  assign(".sink", sink, envir = outer)
  snap <- function(env) assign("locals", snapshot(env), envir = sink)
  environment(snap) <- list2env(list(sink = sink), parent = globalenv())
  assign(".snap", snap, envir = outer)
  sink
}

snapshot <- function(env) {
  names <- intersect(bc_snapshot_names, ls(env, all.names = TRUE, sorted = FALSE))
  names <- sort(names, method = "radix")
  out <- lapply(names, get, envir = env)
  names(out) <- names
  out
}

# Runs thunk, recording its value, visibility, warnings and error.
capture <- function(thunk) {
  warnings <- list()
  res <- tryCatch(
    withCallingHandlers(
      {
        r <- withVisible(thunk())
        list(value = r$value, visible = r$visible, error = NULL)
      },
      warning = function(w) {
        warnings[[length(warnings) + 1L]] <<- c(paste(class(w), collapse = "/"), conditionMessage(w))
        invokeRestart("muffleWarning")
      }
    ),
    error = function(e) list(value = NULL, visible = NA, error = c(paste(class(e), collapse = "/"), conditionMessage(e)))
  )
  res$warnings <- warnings
  res
}

# One mode, two runs. Returns a list of two results, or the compiler's
# error.
run_mode <- function(p, mode) {
  toplevel <- startsWith(mode, "compile") || mode == "toplevel"
  outer <- new.env(parent = baseenv())
  if (toplevel) {
    expr <- render_toplevel(p)
    if (is.null(expr)) {
      return(NULL)
    }
  } else {
    f <- render_closure(p)
    environment(f) <- outer
  }
  reset_outer(outer, p)
  level <- if (grepl("O[0-3]$", mode)) as.integer(substring(mode, nchar(mode))) else NA_integer_
  code <- tryCatch(
    switch(mode,
      interpreted = f,
      toplevel = expr,
      jit = f,
      if (toplevel) {
        compiler::compile(expr, outer, options = list(optimize = level))
      } else {
        compiler::cmpfun(f, options = list(optimize = level))
      }
    ),
    error = function(e) structure(list(message = conditionMessage(e)), class = "compile_failed")
  )
  if (inherits(code, "compile_failed")) {
    return(code)
  }
  lapply(1:2, function(run) {
    sink <- reset_outer(outer, p)
    if (toplevel) {
      env <- new.env(parent = outer)
      assign("x", p$x, envir = env)
      assign("y", p$y, envir = env)
      r <- capture(function() eval(code, env))
      r$locals <- snapshot(env)
    } else {
      call <- if (p$shape == "two") as.call(list(code, p$x, p$y)) else as.call(list(code, p$x))
      if (mode == "jit") {
        old <- compiler::enableJIT(3L)
        on.exit(compiler::enableJIT(old))
      }
      r <- capture(function() eval(call, baseenv()))
      if (mode == "jit") {
        compiler::enableJIT(0L)
      }
      r$locals <- sink$locals
    }
    r$enclosing <- snapshot(outer)
    r
  })
}

closure_modes <- c("cmpfun O0", "cmpfun O1", "cmpfun O2", "cmpfun O3", "jit")
toplevel_modes <- c("compile O0", "compile O1", "compile O2", "compile O3")

# --- Comparing ----------------------------------------------------------

strict_identical <- function(a, b) {
  identical(a, b, num.eq = FALSE, single.NA = FALSE, attrib.as.set = FALSE, ignore.bytecode = FALSE, ignore.environment = FALSE, ignore.srcref = FALSE)
}

double_bits <- function(x) writeBin(x, raw(), size = 8L, endian = "big")
sign_bit <- function(x) as.integer(double_bits(x)[[1L]]) >= 128L

# The kinds of difference between two doubles of the same length.
double_kinds <- function(a, b) {
  kinds <- character()
  for (i in seq_along(a)) {
    x <- a[[i]]
    y <- b[[i]]
    if (identical(double_bits(x), double_bits(y))) next
    kinds <- c(kinds, if (is.nan(x) || is.nan(y) || is.na(x) || is.na(y)) {
      if (!(is.na(x) && is.na(y))) {
        "value"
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
  kinds
}

nan_kinds <- c("NA vs NaN", "NaN sign", "NaN payload")

# The kinds of difference between two values; nan_kinds are dropped
# (see the header). character() when they are the same.
value_kinds <- function(a, b) {
  if (strict_identical(a, b)) {
    return(character())
  }
  if (!identical(typeof(a), typeof(b))) {
    return("type")
  }
  if (is.environment(a) || is.function(a) || is.language(a)) {
    return("other")
  }
  if (length(a) != length(b)) {
    return("length")
  }
  kinds <- character()
  aa <- attributes(a)
  ab <- attributes(b)
  if (!strict_identical(aa, ab)) {
    kinds <- c(kinds, if (!identical(names(aa), names(ab))) "attributes" else paste("attribute", unique(unlist(lapply(names(aa), function(n) if (!strict_identical(aa[[n]], ab[[n]])) paste(value_kinds(aa[[n]], ab[[n]]), collapse = ", "))))))
  }
  kinds <- c(kinds, switch(typeof(a),
    double = double_kinds(unclass(a), unclass(b)),
    complex = c(double_kinds(Re(a), Re(b)), double_kinds(Im(a), Im(b))),
    list = unlist(lapply(seq_along(a), function(i) value_kinds(a[[i]], b[[i]]))),
    if (!identical(unclass(a), unclass(b))) "value"
  ))
  setdiff(unique(kinds), c(nan_kinds, paste("attribute", nan_kinds), "attribute "))
}

# A missing argument's error is a "missingArgError" on both sides; its
# first class says where it was caught (see the header).
same_missing_arg <- function(a, b) {
  missing_arg <- function(e) {
    cls <- strsplit(e[[1L]], "/", fixed = TRUE)[[1L]]
    "missingArgError" %in% cls && cls[[1L]] %in% c("evalError", "getvarError")
  }
  !is.null(a) && !is.null(b) && missing_arg(a) && missing_arg(b) &&
    identical(sub("^[^/]*/", "", a[[1L]]), sub("^[^/]*/", "", b[[1L]])) && identical(a[[2L]], b[[2L]])
}

# The differences between an interpreted and a compiled result, as
# "<aspect>: <kind>".
compare_runs <- function(want, got) {
  out <- character()
  # The value and visibility count only when neither side failed: when
  # one did, the error check below says so.
  if (is.null(want$error) && is.null(got$error)) {
    vk <- value_kinds(want$value, got$value)
    if (length(vk)) out <- c(out, paste("value", vk, sep = ": "))
    if (!identical(want$visible, got$visible)) out <- c(out, "visible: differs")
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
  if (!identical(want$error, got$error) && !same_missing_arg(want$error, got$error)) {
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
  for (aspect in c("locals", "enclosing")) {
    a <- want[[aspect]]
    b <- got[[aspect]]
    if (!identical(names(a), names(b))) {
      out <- c(out, paste(aspect, "names", sep = ": "))
    } else {
      k <- unique(unlist(lapply(names(a), function(n) value_kinds(a[[n]], b[[n]]))))
      if (length(k)) out <- c(out, paste(aspect, k, sep = ": "))
    }
  }
  out
}

# Every difference of one mode against its oracle, as "<run>: <aspect>:
# <kind>".
mode_diffs <- function(p, mode, oracle = NULL) {
  toplevel <- startsWith(mode, "compile")
  if (is.null(oracle)) oracle <- run_mode(p, if (toplevel) "toplevel" else "interpreted")
  if (is.null(oracle)) {
    return(character())
  }
  got <- run_mode(p, mode)
  if (inherits(got, "compile_failed")) {
    return("compile: error")
  }
  out <- character()
  for (run in 1:2) {
    d <- compare_runs(oracle[[run]], got[[run]])
    if (run == 2L) d <- setdiff(d, compare_runs(oracle[[1L]], got[[1L]]))
    if (length(d)) out <- c(out, paste(c("first", "second")[[run]], d, sep = ": "))
  }
  out
}

# The class of one difference: "constant pool" (see the header), or the
# constructs of the smallest program that still shows it.
classify <- function(p, mode, diff) {
  if (!diff %in% mode_diffs(bc_unconstify(p), mode)) {
    return("constant pool")
  }
  small <- bc_shrink(p, function(q) diff %in% tryCatch(mode_diffs(q, mode), error = function(e) character()))
  # A smaller program can show only the constant pool where the whole
  # one also showed something else.
  if (!diff %in% mode_diffs(bc_unconstify(small), mode)) {
    return("constant pool")
  }
  cons <- bc_constructs(small)
  key <- intersect(class_priority, cons)
  shape <- grep("^argument ", cons, value = TRUE)
  if (length(key)) {
    paste(c(key[[1L]], shape), collapse = ", ")
  } else if (!length(cons)) {
    "constants only"
  } else {
    paste(c("other", cons[seq_len(min(6L, length(cons)))]), collapse = " ")
  }
}

# The class is the first of these the shrunk program still uses, and
# whether it needs a missing or default argument: the shrinker cannot
# always remove the scaffolding around a construct (an assignment that
# holds the value, a loop the JIT needs), so the whole list of
# constructs would give one bug a new fingerprint on most inputs. The
# special forms and functions come first, the most specific first.
class_priority <- unique(c(
  "switch", "log", "log2", "log10", "log1p", "expm1",
  "floor", "ceiling", "sign", "sqrt", "exp", "cos", "sin", "tan", "acos", "asin", "atan",
  "cosh", "sinh", "tanh", "acosh", "asinh", "atanh", "lgamma", "gamma", "digamma",
  "trigamma", "cospi", "sinpi", "tanpi", "abs", "trunc", "round", "signif",
  "return", bc_math1, bc_math2, bc_summary, "rep", "rep_len", "rep.int", "seq_len", ":", "vector", "attr",
  "[[", "[", "$", bc_arith, bc_compare, "&", "|", "&&", "||", "!",
  "if", "for", "while", "repeat", "break", "next", "{",
  c(outer(c("<-", "=", "<<-"), c("var", "index", "dollar", "names_index", "nested", "attr", "names", "length"), paste))
))

# The constructs whose results come from the C library's <math.h>.
libm_functions <- c(
  "exp", "expm1", "log1p", "cos", "sin", "tan", "acos", "asin", "atan", "cosh",
  "sinh", "tanh", "acosh", "asinh", "atanh", "lgamma", "gamma", "digamma",
  "trigamma", "log", "log2", "log10", "atan2", "beta", "lbeta", "choose",
  "lchoose", "^", "Mod", "Arg"
)

test_one_input <- function(data) {
  p <- decode_program(data)
  oracles <- list(
    closure = run_mode(p, "interpreted"),
    toplevel = run_mode(p, "toplevel")
  )
  # The interpreter is the oracle here, so nothing judges its own
  # results: the platforms must agree on them.
  # ?Arithmetic: %% "can be subject to catastrophic loss of accuracy if
  # x is much larger than y, and a warning is given", and its results
  # "may be platform-dependent" (R's myfmod() works in long double).
  modulus <- if (grepl("complete loss of accuracy in modulus", paste(unlist(oracles), collapse = " "), fixed = TRUE)) {
    "?Arithmetic: %% with complete loss of accuracy is platform-dependent"
  }
  # R calls the C library for these, and C11 5.2.4.2.2p6 leaves "The
  # accuracy of the floating-point operations ... and of the library
  # functions in <math.h>" to the implementation: Windows x64's asinh(1)
  # is 1 ulp from the correctly rounded value. Stage 11 checks them
  # against MPFR.
  if (is.null(modulus) && any(libm_functions %in% bc_constructs(p))) {
    modulus <- "C11 5.2.4.2.2p6: the accuracy of <math.h> functions is implementation-defined"
  }
  # Messages quote with directional quotes on Unix-alikes and ASCII ones
  # on Windows (?sQuote: "The choice of the appropriate quotation marks
  # depends on both the locale and the available character sets"), so
  # they are compared with ASCII quotes.
  ascii_quotes <- function(x) {
    if (is.character(x)) {
      gsub("[\u2018\u2019]", "'", gsub("[\u201c\u201d]", "\"", x))
    } else if (is.list(x) && !is.object(x)) {
      x[] <- lapply(x, ascii_quotes)
      x
    } else {
      x
    }
  }
  platform_output("interpreted", ascii_quotes(oracles$closure), documented = modulus)
  platform_output("toplevel", ascii_quotes(oracles$toplevel), documented = modulus)
  failures <- character()
  classes <- list()
  for (mode in c(closure_modes, toplevel_modes)) {
    oracle <- oracles[[if (startsWith(mode, "compile")) "toplevel" else "closure"]]
    if (is.null(oracle)) next
    for (d in mode_diffs(p, mode, oracle)) {
      # A jit difference that cmpfun O2 (the JIT's own level) shows too
      # takes its class from there: a smaller program falls below the
      # JIT's threshold and is not compiled, so shrinking stops early.
      same <- classes[[paste("cmpfun O2", sub("^second: ", "first: ", d))]]
      cls <- if (mode == "jit" && !is.null(same)) same else classify(p, mode, d)
      classes[[paste(mode, d)]] <- cls
      failures <- c(failures, paste(mode, d, cls, sep = ": "))
    }
  }
  if (length(failures)) {
    stop(errorCondition(paste(unique(failures), collapse = "\n"), class = "check_failure"))
  }
}

fuzz(platform_wrap(test_one_input), engine = "none")
