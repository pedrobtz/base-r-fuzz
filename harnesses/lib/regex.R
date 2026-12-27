# Stage 12: shared by the regex_perl, regex_tre and regex_fixed
# harnesses. Each input is a small program: a pattern (an AST rendered
# as PCRE or POSIX ERE syntax, or a literal), a replacement, up to three
# subject strings with their encodings, and ignore.case. Every input is
# run through grepl(), regexpr(), gregexpr(), regexec(), sub(), gsub(),
# strsplit() and `regmatches<-`, with useBytes = FALSE and TRUE, and
# each result is compared with a model of what the function is meant
# to return, built here on an independent matcher:
#   - perl = TRUE: PCRE2 called directly (oracle::pcre_match()), with
#     the options R documents (UTF mode unless useBytes; the C library's
#     character tables otherwise, as pcre2_maketables() makes them);
#   - TRE: PCRE2's DFA matcher (leftmost-longest, the POSIX rule for
#     the whole match) on the same pattern in PCRE syntax, with '.'
#     matching a newline and '$' only at the end, as in POSIX;
#   - fixed = TRUE: a plain byte search written here.
# The models follow R's help pages; where the help is silent they follow
# the iteration R's grep.c uses, which each harness header records.
#
# Strings are compared as bytes: under useBytes the bytes R stores
# (CHAR()), otherwise the UTF-8 text (latin1 translated). The encoding
# marks are checked against ?sub's and ?strsplit's Value sections.

rx_seconds <- 10

# --- Reading an input ---------------------------------------------------

# A reader over the input's bytes; past the end it gives 0.
rx_reader <- function(bytes) {
  pos <- 0L
  n <- length(bytes)
  function() {
    pos <<- pos + 1L
    if (pos > n) 0L else as.integer(bytes[[pos]])
  }
}

# The characters subjects, literals and replacements are drawn from:
# ASCII letters, digits and the metacharacters of both syntaxes; Latin-1
# letters (é É ÿ ß µ); characters whose case mapping changes their
# UTF-8 length (ɐ to Ɐ, Ⱥ to ⱥ, ı to I, İ to i); characters outside
# Latin-1 (€, 中, Σ σ ς, the Kelvin sign, ſ) and outside the BMP (𝒳, 😀).
# 0x80..0x9F are left out: ?Encoding maps them by CP1252 when a latin1
# string is translated, which utf8_iconv checks.
rx_common <- c(0x61, 0x62, 0x63, 0x61, 0x62, 0x63, 0x61, 0x62)
rx_other <- c(
  0x41, 0x42, 0x78, 0x30, 0x31, 0x5f, 0x20, 0x0a, 0x2e, 0x2b, 0x2a, 0x28, 0x29,
  0x5b, 0x5d, 0x5c, 0x5e, 0x24, 0x7c, 0x7b, 0x7d, 0x3f, 0x2d, 0x23,
  0xe9, 0xc9, 0xff, 0xdf, 0xb5,
  0x250, 0x23a, 0x131, 0x130,
  0x20ac, 0x4e2d, 0x3a3, 0x3c3, 0x3c2, 0x212a, 0x17f,
  0x1d4b3, 0x1f600
)
rx_char <- function(b) {
  if (b %% 2L == 0L) rx_common[[(b %/% 2L) %% length(rx_common) + 1L]] else rx_other[[(b %/% 2L) %% length(rx_other) + 1L]]
}

rx_ascii_cp <- function(cps) all(cps < 0x80)

# --- Patterns -----------------------------------------------------------

# An AST node is a list with a type: lit (cp), any, class (items, negate),
# group (child, capture, name), alt (children), cat (children), rep
# (child, min, max, mode), bol, eol, and for PCRE only esc (\d \w \s \D
# \W \S), wordb (\b \B), look (child, behind, negate), backref (k).
# dialect "pcre" uses all of them, "ere" the syntax both accept.
rx_posix <- c("alpha", "digit", "space", "upper", "lower", "punct", "alnum")

rx_class_items <- function(rd, dialect) {
  n <- 1L + rd() %% 3L
  items <- lapply(seq_len(n), function(i) {
    k <- rd() %% 8L
    if (k < 4L) {
      # never "[", which in a POSIX bracket could start [: [. or [=
      cp <- rx_char(rd())
      list(kind = "cp", cp = if (cp == 0x5b) 0x61 else cp)
    } else if (k < 6L) {
      # A range's ends are never ] - ^ [ or a backslash, which POSIX
      # brackets cannot hold there.
      bad <- utf8ToInt("]-^[\\")
      lo <- rx_char(rd())
      hi <- rx_char(rd())
      if (lo %in% bad) lo <- 0x61
      if (hi %in% bad) hi <- 0x63
      if (lo > hi) {
        t <- lo
        lo <- hi
        hi <- t
      }
      list(kind = "range", lo = lo, hi = hi)
    } else if (k == 6L || dialect == "ere") {
      list(kind = "posix", name = rx_posix[[rd() %% length(rx_posix) + 1L]])
    } else {
      list(kind = "esc", esc = c("d", "w", "s")[[rd() %% 3L + 1L]])
    }
  })
  # "[^]" and "[^^]" are not what they seem in POSIX: a class of "^"
  # alone gets an "a" too.
  if (all(vapply(items, function(it) it$kind == "cp" && it$cp == 0x5e, TRUE))) items <- c(items, list(list(kind = "cp", cp = 0x61)))
  items
}

rx_atom <- function(rd, dialect, depth, state) {
  k <- rd() %% (if (dialect == "pcre") 24L else 18L)
  if (k < 8L || depth >= 3L) {
    return(list(type = "lit", cp = rx_char(rd())))
  }
  switch(as.character(k),
    "8" = ,
    "9" = list(type = "any"),
    "10" = ,
    "11" = list(type = "class", items = rx_class_items(rd, dialect), negate = rd() %% 3L == 0L),
    "12" = ,
    "13" = {
      state$groups <- state$groups + 1L
      name <- if (dialect == "pcre" && rd() %% 4L == 0L) paste0("g", state$groups) else NULL
      capture <- dialect == "ere" || rd() %% 4L != 0L
      if (!capture) state$groups <- state$groups - 1L
      list(type = "group", child = rx_node(rd, dialect, depth + 1L, state), capture = capture, name = name)
    },
    "14" = list(type = "bol"),
    "15" = list(type = "eol"),
    "16" = ,
    "17" = {
      m <- rd() %% 3L
      mode <- if (dialect == "pcre") c("greedy", "greedy", "lazy", "possessive")[[rd() %% 4L + 1L]] else "greedy"
      max <- switch(rd() %% 4L + 1L, m, m + rd() %% 3L, Inf, Inf)
      child <- rx_atom(rd, dialect, depth + 1L, state)
      if (child$type %in% c("bol", "eol", "wordb", "look", "rep")) child <- list(type = "lit", cp = rx_char(rd()))
      list(type = "rep", child = child, min = m, max = max, mode = mode)
    },
    "18" = ,
    "19" = list(type = "esc", esc = c("d", "w", "s", "D", "W", "S")[[rd() %% 6L + 1L]]),
    "20" = list(type = "wordb", negate = rd() %% 2L == 1L),
    "21" = ,
    "22" = {
      behind <- rd() %% 2L == 1L
      # A lookbehind holds literals only, so its length is fixed in
      # every PCRE2 version (10.43 allows more; R may have an older one).
      child <- if (behind) {
        list(type = "cat", children = lapply(seq_len(1L + rd() %% 2L), function(i) list(type = "lit", cp = rx_char(rd()))))
      } else {
        rx_node(rd, dialect, depth + 1L, state)
      }
      list(type = "look", child = child, behind = behind, negate = rd() %% 2L == 1L)
    },
    "23" = if (state$groups > 0L) list(type = "backref", k = 1L + rd() %% state$groups) else list(type = "lit", cp = rx_char(rd()))
  )
}

rx_node <- function(rd, dialect, depth, state) {
  k <- rd() %% 8L
  if (k < 2L && depth < 3L) {
    n <- 2L + rd() %% 2L
    list(type = "alt", children = lapply(seq_len(n), function(i) rx_seq(rd, dialect, depth + 1L, state)))
  } else {
    rx_seq(rd, dialect, depth, state)
  }
}

rx_seq <- function(rd, dialect, depth, state) {
  n <- 1L + rd() %% (if (depth == 0L) 4L else 3L)
  kids <- lapply(seq_len(n), function(i) rx_atom(rd, dialect, depth, state))
  if (length(kids) == 1L) kids[[1L]] else list(type = "cat", children = kids)
}

rx_pattern <- function(rd, dialect) {
  state <- new.env()
  state$groups <- 0L
  rx_node(rd, dialect, 0L, state)
}

rx_utf8 <- function(cps) {
  if (!length(cps)) {
    return(raw())
  }
  charToRaw(intToUtf8(cps))
}

# PCRE metacharacters outside a class, and inside one.
rx_meta <- utf8ToInt("\\^$.|?*+()[]{}#")
rx_cmeta <- utf8ToInt("\\]^-[")
rx_hex <- function(cp) sprintf("\\x{%x}", cp)

rx_render_cp <- function(cp, inclass, dialect) {
  if (dialect == "pcre") {
    if (cp %in% (if (inclass) rx_cmeta else rx_meta)) paste0("\\", intToUtf8(cp)) else intToUtf8(cp)
  } else {
    # POSIX ERE: outside a bracket, a backslash makes . [ \ ( ) * + ? {
    # | ^ $ literal; ] and } are ordinary. Inside one there are no
    # escapes, so the class renderer places ] - ^ itself.
    if (!inclass && cp %in% utf8ToInt("\\^$.|?*+()[{")) paste0("\\", intToUtf8(cp)) else intToUtf8(cp)
  }
}

rx_render_class <- function(node, dialect) {
  items <- node$items
  if (dialect == "pcre") {
    body <- vapply(items, function(it) {
      switch(it$kind,
        cp = rx_render_cp(it$cp, TRUE, dialect),
        range = paste0(rx_render_cp(it$lo, TRUE, dialect), "-", rx_render_cp(it$hi, TRUE, dialect)),
        posix = paste0("[:", it$name, ":]"),
        esc = paste0("\\", it$esc)
      )
    }, "")
    return(paste0("[", if (node$negate) "^", paste(body, collapse = ""), "]"))
  }
  # ERE: ] first, - last, ^ not first, [ never (it could start [: [. [=),
  # and \ is an ordinary character. A range whose end is one of these is
  # written as its single characters instead.
  bad <- utf8ToInt("]-^[\\")
  cps <- integer()
  parts <- character()
  for (it in items) {
    if (it$kind == "cp") {
      cps <- c(cps, it$cp)
    } else if (it$kind == "range") {
      if (it$lo %in% bad || it$hi %in% bad) cps <- c(cps, it$lo, it$hi) else parts <- c(parts, paste0(intToUtf8(it$lo), "-", intToUtf8(it$hi)))
    } else if (it$kind == "posix") {
      parts <- c(parts, paste0("[:", it$name, ":]"))
    }
  }
  cps <- unique(cps[cps != utf8ToInt("[")])
  first <- if (utf8ToInt("]") %in% cps) "]" else ""
  last <- if (utf8ToInt("-") %in% cps) "-" else ""
  caret <- if (utf8ToInt("^") %in% cps) "^" else ""
  mid <- intToUtf8(setdiff(cps, utf8ToInt("]-^")), multiple = TRUE)
  body <- paste0(first, paste(c(mid, parts), collapse = ""), caret, last)
  if (!nzchar(body)) body <- "a"
  # "^" alone would be a negation, or "[^]"
  if (identical(body, "^")) body <- "a^"
  paste0("[", if (node$negate) "^", body, "]")
}

rx_quant <- function(node) {
  q <- if (node$min == 0L && node$max == Inf) {
    "*"
  } else if (node$min == 1L && node$max == Inf) {
    "+"
  } else if (node$min == 0L && node$max == 1L) {
    "?"
  } else if (node$max == Inf) {
    sprintf("{%d,}", node$min)
  } else if (node$max == node$min) {
    sprintf("{%d}", node$min)
  } else {
    sprintf("{%d,%d}", node$min, node$max)
  }
  q
}

# dialect: "pcre" for perl = TRUE and the DFA oracle, "ere" for TRE.
# group_open: what opens a group that only groups ("(?:" or "(").
rx_render <- function(node, dialect) {
  r <- function(n) rx_render(n, dialect)
  switch(node$type,
    lit = rx_render_cp(node$cp, FALSE, dialect),
    any = ".",
    class = rx_render_class(node, dialect),
    group = {
      open <- if (!node$capture) "(?:" else if (!is.null(node$name)) paste0("(?<", node$name, ">") else "("
      paste0(open, r(node[["child"]]), ")")
    },
    alt = paste(vapply(node$children, r, ""), collapse = "|"),
    cat = paste(vapply(node$children, function(k) if (k$type == "alt") paste0(if (dialect == "pcre") "(?:" else "(", r(k), ")") else r(k), ""), collapse = ""),
    rep = {
      child <- node[["child"]]
      inner <- r(child)
      # A literal outside ASCII is several bytes: grouped, so that the
      # quantifier applies to all of them in a byte mode too.
      wrap <- child$type %in% c("cat", "alt", "rep") || (child$type == "lit" && child$cp >= 0x80)
      if (wrap) inner <- paste0(if (dialect == "pcre") "(?:" else "(", inner, ")")
      paste0(inner, rx_quant(node), switch(node$mode, greedy = "", lazy = "?", possessive = "+"))
    },
    bol = "^",
    eol = "$",
    esc = paste0("\\", node$esc),
    wordb = if (node$negate) "\\B" else "\\b",
    look = paste0("(?", if (node$behind) "<", if (node$negate) "!" else "=", r(node[["child"]]), ")"),
    backref = paste0("\\", node$k),
    # nodes only the emulations of TRE below make
    empty = "(?:)",
    fail = "(?!)",
    ranges = paste0("(?-i:[", paste(sprintf("\\x{%x}-\\x{%x}", node$lo, node$hi), collapse = ""), "])")
  )
}

# --- TRE's own readings, for labelling its findings ------------------------
#
# When TRE differs from the oracle, the harness asks whether it gives
# what one of these emulations of a known TRE defect gives; if so, the
# fingerprint names the defect instead of "differs".

# rbugs-NN: tre_match_empty() (tre-compile.c) follows one empty path
# through a node: the first nullable branch of an alternation, and the
# argument of a repeat when that is nullable. Its anchors are then
# required for every empty match of the node, so "^|$" matches only at
# the start and "a(^)?b" never matches. The ERE's language as TRE builds
# it: nonempty matches as POSIX says, empty ones only under the chosen
# path's anchors. Returns list(nul, anchors, ne (an AST or NULL), flag:
# whether TRE loses an empty path here).
rx_tre_lang <- function(node) {
  anchors_node <- function(a) {
    if (!length(a)) list(type = "empty") else if (length(a) == 1L) list(type = a) else list(type = "cat", children = lapply(a, function(t) list(type = t)))
  }
  whole <- function(l) {
    if (!l$nul) {
      return(l$ne)
    }
    if (is.null(l$ne)) anchors_node(l$anchors) else list(type = "alt", children = list(l$ne, anchors_node(l$anchors)))
  }
  alt_of <- function(kids) {
    kids <- Filter(Negate(is.null), kids)
    if (!length(kids)) NULL else if (length(kids) == 1L) kids[[1L]] else list(type = "alt", children = kids)
  }
  cat_of <- function(kids) {
    if (any(vapply(kids, is.null, TRUE))) {
      return(NULL)
    }
    kids <- Filter(function(k) k$type != "empty", kids)
    if (!length(kids)) list(type = "empty") else if (length(kids) == 1L) kids[[1L]] else list(type = "cat", children = kids)
  }
  lang_cat <- function(ls) {
    flag <- any(vapply(ls, `[[`, TRUE, "flag"))
    nul <- all(vapply(ls, `[[`, TRUE, "nul"))
    anchors <- if (nul) unique(unlist(lapply(ls, `[[`, "anchors"))) else character()
    alts <- list()
    before <- character()
    for (i in seq_along(ls)) {
      if (!is.null(ls[[i]]$ne)) {
        rest <- lapply(ls[-seq_len(i)], whole)
        alts[[length(alts) + 1L]] <- cat_of(c(list(anchors_node(unique(before)), ls[[i]]$ne), rest))
      }
      if (!ls[[i]]$nul) break
      before <- c(before, ls[[i]]$anchors)
    }
    list(nul = nul, anchors = anchors, ne = alt_of(alts), flag = flag)
  }
  # TRE's iteration: min 0 or 1, max 1 or Inf (tre_expand_ast() makes
  # the others from copies).
  lang_iter <- function(l, min, max) {
    flag <- l$flag || (min == 0L && l$nul && length(l$anchors) > 0L)
    ne <- if (is.null(l$ne)) NULL else if (max == 1L) l$ne else list(type = "rep", child = l$ne, min = 1L, max = Inf, mode = "greedy")
    list(nul = min == 0L || l$nul, anchors = if (l$nul) l$anchors else character(), ne = ne, flag = flag)
  }
  switch(node$type,
    lit = ,
    any = ,
    class = ,
    esc = list(nul = FALSE, anchors = character(), ne = node, flag = FALSE),
    empty = list(nul = TRUE, anchors = character(), ne = NULL, flag = FALSE),
    bol = list(nul = TRUE, anchors = "bol", ne = NULL, flag = FALSE),
    eol = list(nul = TRUE, anchors = "eol", ne = NULL, flag = FALSE),
    group = rx_tre_lang(node[["child"]]),
    alt = {
      ls <- lapply(node$children, rx_tre_lang)
      nuls <- vapply(ls, `[[`, TRUE, "nul")
      flag <- any(vapply(ls, `[[`, TRUE, "flag"))
      anchors <- character()
      if (any(nuls)) {
        anchors <- ls[[which(nuls)[[1L]]]]$anchors
        # an empty path elsewhere that needs less than the chosen one
        flag <- flag || any(vapply(ls[nuls], function(l) !all(anchors %in% l$anchors), TRUE))
      }
      list(nul = any(nuls), anchors = anchors, ne = alt_of(lapply(ls, `[[`, "ne")), flag = flag)
    },
    cat = lang_cat(lapply(node$children, rx_tre_lang)),
    rep = {
      l <- rx_tre_lang(node[["child"]])
      min <- node$min
      max <- node$max
      if (min == 0L && max == 0L) {
        list(nul = TRUE, anchors = character(), ne = NULL, flag = l$flag)
      } else if (min <= 1L && max <= 1L) {
        lang_iter(l, min, max)
      } else {
        # min copies, then a starred copy or nested optional copies
        seq1 <- rep(list(l), min)
        seq2 <- if (max == Inf) {
          lang_iter(l, 0L, Inf)
        } else {
          s <- NULL
          for (j in seq_len(max - min)) s <- lang_iter(if (is.null(s)) l else lang_cat(list(l, s)), 0L, 1L)
          s
        }
        lang_cat(c(seq1, if (!is.null(seq2)) list(seq2)))
      }
    }
  )
}

rx_tre_whole <- function(node) {
  l <- rx_tre_lang(node)
  ast <- if (!l$nul) {
    l$ne %||% list(type = "fail")
  } else {
    a <- if (!length(l$anchors)) list(type = "empty") else list(type = "cat", children = lapply(l$anchors, function(t) list(type = t)))
    if (is.null(l$ne)) a else list(type = "alt", children = list(l$ne, a))
  }
  list(ast = ast, flag = l$flag)
}

# rbugs-NN: tre_parse_bracket() (tre-parse.c) builds a negated bracket's
# complement from its items sorted by their first code; where an item
# overlaps the one before, it raises curr_max but leaves curr_min, so the
# next gap starts too early and "[^aa-b]" matches "b". qsort() is not
# stable, so items with the same first code come in either order: `ties`
# says which ("first" or "last"; "right" gives the true complement).
# Under REG_USEBYTES (top 0xFF, R's byte mode) a POSIX class is an item
# too: tre_expand_ctype() makes it ranges of bytes, so "[^a[:lower:]]"
# matches "b". Only ASCII items are emulated, and classes only in the
# byte mode (in the other, classes are checked apart, and the harness
# does not judge classes outside ASCII).
rx_ascii_class <- function(name, icase) {
  v <- switch(name,
    alpha = c(0x41:0x5a, 0x61:0x7a),
    digit = 0x30:0x39,
    space = c(0x09:0x0d, 0x20),
    upper = 0x41:0x5a,
    lower = 0x61:0x7a,
    punct = c(0x21:0x2f, 0x3a:0x40, 0x5b:0x60, 0x7b:0x7e),
    alnum = c(0x30:0x39, 0x41:0x5a, 0x61:0x7a)
  )
  if (icase && name %in% c("upper", "lower")) v <- c(0x41:0x5a, 0x61:0x7a)
  v <- sort(unique(v))
  breaks <- c(0L, which(diff(v) != 1L), length(v))
  lapply(seq_len(length(breaks) - 1L), function(k) c(v[[breaks[[k]] + 1L]], v[[breaks[[k + 1L]]]]))
}

rx_tre_negclass <- function(node, icase, ties, top) {
  items <- list()
  for (it in node$items) {
    if (it$kind == "posix" && top == 0xff) {
      items <- c(items, rx_ascii_class(it$name, icase))
      next
    }
    if (!it$kind %in% c("cp", "range")) {
      return(NULL)
    }
    lo <- if (it$kind == "cp") it$cp else it$lo
    hi <- if (it$kind == "cp") it$cp else it$hi
    if (hi >= 0x80) {
      return(NULL)
    }
    items[[length(items) + 1L]] <- c(lo, hi)
    if (icase) {
      # tre_parse_bracket_items(): the other case, in runs
      c0 <- lo
      while (c0 <= hi) {
        up <- c0 >= 0x61 && c0 <= 0x7a
        down <- c0 >= 0x41 && c0 <= 0x5a
        if (up || down) {
          d <- if (up) -32L else 32L
          cmin <- ccurr <- c0 + d
          c0 <- c0 + 1L
          while (c0 <= hi && (if (up) c0 >= 0x61 && c0 <= 0x7a else c0 >= 0x41 && c0 <= 0x5a) && c0 + d == ccurr + 1L) {
            ccurr <- c0 + d
            c0 <- c0 + 1L
          }
          items[[length(items) + 1L]] <- c(cmin, ccurr)
        } else {
          c0 <- c0 + 1L
        }
      }
    }
  }
  mins <- vapply(items, `[[`, 0, 1L)
  ord <- if (ties == "last") order(mins, -seq_along(mins)) else order(mins, seq_along(mins))
  curr_min <- 0
  curr_max <- 0
  lo <- numeric()
  hi <- numeric()
  for (j in ord) {
    mn <- items[[j]][[1L]]
    mx <- items[[j]][[2L]]
    if (mn < curr_max) {
      curr_max <- max(mx + 1, curr_max)
      # what the complement needs, and TRE does not do
      if (ties == "right") curr_min <- curr_max
    } else {
      curr_max <- mn - 1
      if (curr_max >= curr_min) {
        lo <- c(lo, curr_min)
        hi <- c(hi, curr_max)
      }
      curr_min <- curr_max <- mx + 1
    }
  }
  lo <- c(lo, curr_min)
  hi <- c(hi, top)
  keep <- lo <= hi
  list(type = "ranges", lo = lo[keep], hi = hi[keep])
}

# The AST with each negated bracket as TRE builds it, or NULL when no
# bracket comes out differently.
rx_tre_brackets <- function(ast, icase, ties, top) {
  changed <- FALSE
  walk <- function(node) {
    if (node$type == "class" && node$negate) {
      em <- rx_tre_negclass(node, icase, ties, top)
      if (!is.null(em)) {
        right <- rx_tre_negclass(node, icase, "right", top)
        if (!identical(em, right)) {
          changed <<- TRUE
          return(em)
        }
      }
      return(node)
    }
    if (!is.null(node[["child"]])) node[["child"]] <- walk(node[["child"]])
    if (!is.null(node$children)) node$children <- lapply(node$children, walk)
    node
  }
  out <- walk(ast)
  if (changed) out
}

# The AST in PCRE syntax for the DFA oracle of an ERE: groups become
# non-capturing (the DFA has no captures), the rest is the same.
rx_render_dfa <- function(node) {
  plain <- function(node) {
    if (node$type == "group") node$capture <- FALSE
    if (!is.null(node[["child"]])) node[["child"]] <- plain(node[["child"]])
    if (!is.null(node$children)) node$children <- lapply(node$children, plain)
    node
  }
  rx_render(plain(node), "pcre")
}

rx_features <- function(node) {
  out <- node$type
  if (node$type == "class") out <- c(out, vapply(node$items, `[[`, "", "kind"))
  if (!is.null(node[["child"]])) out <- c(out, rx_features(node[["child"]]))
  for (k in node$children) out <- c(out, rx_features(k))
  unique(out)
}

# Capturing groups in render order (the ERE's are all capturing).
rx_ngroups <- function(node, dialect) {
  n <- if (node$type == "group" && (node$capture || dialect == "ere")) 1L else 0L
  if (!is.null(node[["child"]])) n <- n + rx_ngroups(node[["child"]], dialect)
  for (k in node$children) n <- n + rx_ngroups(k, dialect)
  if (node$type == "cat" && dialect == "ere") n <- n + sum(vapply(node$children, function(k) k$type == "alt", TRUE))
  if (node$type == "rep" && dialect == "ere") {
    child <- node[["child"]]
    if (child$type %in% c("cat", "alt", "rep") || (child$type == "lit" && child$cp >= 0x80)) n <- n + 1L
  }
  n
}

# --- Replacements -------------------------------------------------------

# A list of parts: list(kind = "text", cps), "ref" (k), "case" (U, L,
# E), "esc" (a backslash before a character, which gives the character).
rx_replacement <- function(rd, dialect, ngroups) {
  n <- rd() %% 4L
  lapply(seq_len(n), function(i) {
    k <- rd() %% 8L
    if (k < 3L || dialect == "fixed") {
      list(kind = "text", cps = vapply(seq_len(1L + rd() %% 2L), function(j) rx_char(rd()), 0))
    } else if (k < 5L && dialect != "tre") {
      list(kind = "ref", k = 1L + rd() %% max(1L, min(ngroups + 1L, 9L)))
    } else if (k < 7L && dialect == "pcre") {
      list(kind = "case", what = c("U", "L", "E")[[rd() %% 3L + 1L]])
    } else {
      cp <- rx_char(rd())
      # \\1 to \\9, \\U, \\L and \\E are not escapes
      if (cp %in% utf8ToInt("123456789ULE")) list(kind = "text", cps = cp) else list(kind = "esc", cp = cp)
    }
  })
}

# The replacement as R reads it. A literal backslash in text is
# doubled; under fixed = TRUE the text is literal.
rx_render_replacement <- function(parts, fixed = FALSE) {
  s <- vapply(parts, function(p) {
    switch(p$kind,
      text = {
        t <- intToUtf8(p$cps)
        if (fixed) t else gsub("\\", "\\\\", t, fixed = TRUE)
      },
      ref = paste0("\\", p$k),
      case = paste0("\\", p$what),
      esc = if (fixed) paste0("\\", intToUtf8(p$cp)) else paste0("\\", intToUtf8(p$cp))
    )
  }, "")
  paste(s, collapse = "")
}

# --- Subjects and encodings ---------------------------------------------

# Each subject: list(enc, cps, raw). enc is "native" (unmarked, UTF-8 in
# this locale), "UTF-8", "latin1" (only Latin-1 characters), "bytes" (the
# UTF-8 bytes marked "bytes"), "invalid" (unmarked bytes that need not
# be UTF-8) or "NA".
rx_encs <- c("native", "UTF-8", "UTF-8", "latin1", "bytes", "invalid", "native", "NA")

rx_subject <- function(rd, enc = NULL) {
  enc <- enc %||% rx_encs[[rd() %% length(rx_encs) + 1L]]
  n <- rd() %% 9L
  if (enc == "invalid") {
    bytes <- as.raw(vapply(seq_len(max(1L, n)), function(i) {
      b <- rd()
      if (b %% 3L == 0L) as.integer(0x80 + b %% 0x7f) else as.integer(charToRaw(intToUtf8(rx_char(b)))[[1L]])
    }, 0L))
    bytes[bytes == as.raw(0)] <- as.raw(0x61)
    return(list(enc = enc, cps = NULL, raw = bytes))
  }
  cps <- vapply(seq_len(n), function(i) rx_char(rd()), 0)
  if (enc == "latin1") {
    cps <- ifelse(cps > 0xff, 0x61, cps)
  }
  list(enc = enc, cps = cps, raw = if (enc == "latin1") as.raw(cps) else rx_utf8(cps))
}

# The R string, marked as asked. ASCII strings carry no mark (?Encoding).
rx_string <- function(sub) {
  if (sub$enc == "NA") {
    return(NA_character_)
  }
  s <- rawToChar(sub$raw)
  if (sub$enc %in% c("UTF-8", "latin1", "bytes")) Encoding(s) <- sub$enc
  s
}

rx_is_ascii_raw <- function(b) all(b < as.raw(0x80))

rx_valid_utf8 <- function(b) {
  if (!length(b)) {
    return(TRUE)
  }
  isTRUE(oracle::utf8_valid(b))
}

# What R works on for a string: its CHAR() bytes under useBytes, else
# its UTF-8 text, or NULL when it is not valid (R warns or fails).
rx_work <- function(s, bytes_mode) {
  if (is.na(s)) {
    return(NULL)
  }
  b <- charToRaw(s)
  if (bytes_mode) {
    return(b)
  }
  if (Encoding(s) == "latin1") {
    return(rx_utf8(as.integer(b)))
  }
  if (rx_valid_utf8(b)) b else NULL
}

# R's choice of mode (grep.c): useBytes is forced by an input marked
# "bytes" or when every input is ASCII. index.type is "bytes" only for
# an explicit useBytes or a "bytes" input.
rx_mode <- function(strings, useBytes) {
  s <- strings[!is.na(strings)]
  enc <- Encoding(s)
  any_bytes <- any(enc == "bytes")
  all_ascii <- all(vapply(s, function(x) rx_is_ascii_raw(charToRaw(x)), TRUE))
  bytes <- useBytes || any_bytes || all_ascii
  list(
    bytes = bytes,
    itype = if (useBytes || any_bytes) "bytes" else "chars",
    any_bytes = any_bytes,
    explicit = useBytes,
    any_marked = any(enc %in% c("UTF-8", "latin1"))
  )
}

# Byte offset to a 0-based character offset in UTF-8.
rx_nchars <- function(b, upto) {
  if (upto <= 0L) {
    return(0L)
  }
  sum((as.integer(b[seq_len(upto)]) %/% 64L) != 2L)
}

# The byte length of the UTF-8 character starting at byte i (0-based).
rx_clen <- function(b, i) {
  c0 <- as.integer(b[[i + 1L]])
  if (c0 < 0xc0) 1L else if (c0 < 0xe0) 2L else if (c0 < 0xf0) 3L else 4L
}

rx_slice <- function(b, from, to) {
  # bytes [from, to), 0-based
  if (to <= from) raw() else b[(from + 1L):to]
}

# --- Matchers -----------------------------------------------------------

# A matcher is function(b, offset, notbol) giving the first match at or
# after byte offset `offset` of subject b: NULL for none, or an integer
# vector of byte offsets c(start, end, start1, end1, ...) (-1 unset).
# It stops with class "rx_oracle_gave_up" when the oracle cannot answer.
rx_gave_up <- function(what) stop(errorCondition(what, class = "rx_oracle_gave_up"))

rx_pcre_matcher <- function(pattern_raw, flags) {
  function(b, offset, notbol = FALSE) {
    f <- flags + if (notbol) oracle::pcre_flags[["notbol"]] else 0L
    r <- oracle::pcre_match(pattern_raw, b, offset, f)
    if (r[[1L]] == -1L) {
      return(NULL)
    }
    if (r[[1L]] < 0L) rx_gave_up(if (r[[1L]] == -2L) "compile" else "match")
    r[-1L]
  }
}

# fixed = TRUE: the first occurrence of the needle's bytes.
rx_fixed_matcher <- function(needle) {
  n <- length(needle)
  function(b, offset, notbol = FALSE) {
    if (n == 0L) {
      return(c(offset, offset))
    }
    last <- length(b) - n
    i <- offset
    while (i <= last) {
      if (b[[i + 1L]] == needle[[1L]] && identical(b[(i + 1L):(i + n)], needle)) {
        return(c(i, i + n))
      }
      i <- i + 1L
    }
    NULL
  }
}

# --- Models of R's functions --------------------------------------------
#
# Each takes the work bytes w (NULL: invalid input) of one subject and
# returns what R should give, in bytes or characters as `chars` says.

rx_pos <- function(w, off, chars) if (chars) rx_nchars(w, off) else off

# A match as (1-based start, length) and the same for each group; an
# unset group is start 0, length 0, as R's grep.c gives it (TRE's rm_so
# of -1 plus one, PCRE2_UNSET read as -1).
rx_match_record <- function(w, m, chars) {
  k <- length(m) %/% 2L
  st <- integer(k)
  ln <- integer(k)
  for (i in seq_len(k)) {
    s <- m[[2L * i - 1L]]
    e <- m[[2L * i]]
    if (s < 0L) {
      st[[i]] <- 0L
      ln[[i]] <- 0L
    } else {
      st[[i]] <- rx_pos(w, s, chars) + 1L
      ln[[i]] <- rx_pos(w, e, chars) - rx_pos(w, s, chars)
    }
  }
  list(start = st, length = ln)
}

# One step past an empty match at byte i: a character in UTF-8, else a
# byte.
rx_step <- function(w, i, utf8) if (utf8) rx_clen(w, i) else 1L

# gregexpr: every disjoint match, left to right; after an empty match
# the search moves on by one character. No match is tried at the end of
# a non-empty string (grep.c stops there). An empty string is searched
# once, as regexpr() and gsub() search it. For TRE (substring = TRUE)
# each search starts on the rest of the string, with REG_NOTBOL after
# the first, as ?grep's Warning on repeated word boundaries implies.
# empty_none: grep.c's gregexpr_Regexc(), which never searches an empty
# string (rbugs-NN), for labelling.
rx_model_gregexpr <- function(w, find, chars, utf8, substring = FALSE, byte_step = FALSE, empty_none = FALSE) {
  out <- list()
  offset <- 0L
  len <- length(w)
  first <- TRUE
  repeat {
    if (empty_none && len == 0L) break
    m <- if (substring) {
      r <- find(rx_slice(w, offset, len), 0L, notbol = !first)
      if (!is.null(r)) r <- ifelse(r >= 0L, r + offset, r)
      r
    } else {
      find(w, offset, notbol = FALSE)
    }
    first <- FALSE
    if (is.null(m)) break
    out[[length(out) + 1L]] <- m
    offset <- if (m[[2L]] == m[[1L]]) m[[1L]] + rx_step(w, m[[1L]], utf8 && m[[1L]] < len && !byte_step) else m[[2L]]
    if (offset >= len) break
  }
  lapply(out, function(m) rx_match_record(w, m, chars))
}

# sub and gsub: grep.c's loop. After a match the text before it is
# copied and the replacement added, except for an empty match right
# where the previous match ended (sed's rule). The loop stops at the end
# of the string, so no empty match is tried there after another match.
# After an empty match one character is copied. TRE searches the rest
# of the string with REG_NOTBOL; PCRE2 the whole string from an offset,
# with PCRE2_NOTBOL after the first match.
rx_model_sub <- function(w, find, adj, global, utf8, substring = FALSE) {
  len <- length(w)
  out <- raw()
  offset <- 0L
  nmatch <- 0L
  last_end <- -1L
  repeat {
    m <- if (substring) {
      r <- find(rx_slice(w, offset, len), 0L, notbol = nmatch > 0L)
      if (!is.null(r)) r <- ifelse(r >= 0L, r + offset, r)
      r
    } else {
      find(w, offset, notbol = nmatch > 0L)
    }
    if (is.null(m)) break
    nmatch <- nmatch + 1L
    out <- c(out, rx_slice(w, offset, m[[1L]]))
    if (m[[2L]] > last_end) {
      out <- c(out, adj(w, m))
      last_end <- m[[2L]]
    }
    offset <- m[[2L]]
    if (offset >= len || !global) break
    if (m[[2L]] == m[[1L]]) {
      step <- rx_step(w, offset, utf8)
      out <- c(out, rx_slice(w, offset, offset + step))
      offset <- offset + step
    }
  }
  if (!nmatch) {
    return(NULL)
  }
  c(out, rx_slice(w, offset, len))
}

# strsplit: ?strsplit's algorithm. Each search starts afresh on the rest
# of the string (so "^" matches there); an empty match at its start
# gives one character. empty_token, for labelling: what R makes of that
# character instead.
rx_model_strsplit <- function(w, find, utf8, empty_token = NULL) {
  tokens <- list()
  rest <- w
  while (length(rest)) {
    m <- find(rest, 0L, notbol = FALSE)
    if (is.null(m)) break
    if (m[[2L]] > 0L) {
      tokens[[length(tokens) + 1L]] <- rx_slice(rest, 0L, m[[1L]])
      rest <- rx_slice(rest, m[[2L]], length(rest))
    } else {
      step <- rx_step(rest, 0L, utf8)
      ch <- rx_slice(rest, 0L, step)
      tokens[[length(tokens) + 1L]] <- if (is.null(empty_token)) ch else empty_token(ch)
      rest <- rx_slice(rest, step, length(rest))
    }
  }
  if (length(rest)) tokens[[length(tokens) + 1L]] <- rest
  tokens
}

# split = "": the characters (or bytes) of the string.
rx_model_chars <- function(w, utf8) {
  out <- list()
  i <- 0L
  while (i < length(w)) {
    step <- rx_step(w, i, utf8)
    out[[length(out) + 1L]] <- rx_slice(w, i, i + step)
    i <- i + step
  }
  out
}

# The replacement for one match. parts as from rx_replacement(); for
# perl = TRUE, \U and \L convert what follows. ?sub: they "convert the
# rest of the replacement to upper or lower case"; R converts only the
# backreferences (grep.c's R_pcre_string_adj), which `literal_case =
# FALSE` models. In UTF-8 mode a character is converted by the C
# library's towupper()/towlower() (oracle::c_wcase()); in a byte mode
# only ASCII letters change (a byte past 0x7F is not a character in a
# UTF-8 locale).
rx_case <- function(b, how, utf8) {
  if (how == "none" || !length(b)) {
    return(b)
  }
  if (utf8) {
    cps <- utf8ToInt(rawToChar(b))
    return(rx_utf8(oracle::c_wcase(cps, how == "upper")))
  }
  v <- as.integer(b)
  if (how == "upper") v <- ifelse(v >= 0x61 & v <= 0x7a, v - 32L, v) else v <- ifelse(v >= 0x41 & v <= 0x5a, v + 32L, v)
  as.raw(v)
}

rx_adjuster <- function(parts, perl, utf8, literal_case = TRUE, groups_set = Inf) {
  function(w, m) {
    out <- raw()
    how <- "none"
    for (p in parts) {
      if (p$kind == "case") {
        how <- switch(p$what, U = "upper", L = "lower", E = "none")
        next
      }
      piece <- switch(p$kind,
        text = rx_utf8(p$cps),
        esc = rx_utf8(p$cp),
        ref = {
          k <- p$k
          if (2L * k + 2L > length(m) || m[[2L * k + 1L]] < 0L) raw() else rx_slice(w, m[[2L * k + 1L]], m[[2L * k + 2L]])
        }
      )
      if (perl && (literal_case || p$kind == "ref")) piece <- rx_case(piece, how, utf8)
      out <- c(out, piece)
    }
    out
  }
}

# --- Calling R ----------------------------------------------------------

# Calls expr with warnings collected; an error becomes class "failed".
rx_call <- function(expr) {
  warnings <- character()
  setTimeLimit(elapsed = rx_seconds, transient = TRUE)
  on.exit(setTimeLimit())
  value <- withCallingHandlers(
    tryCatch(expr, error = function(e) structure(conditionMessage(e), class = "failed")),
    warning = function(w) {
      warnings <<- c(warnings, conditionMessage(w))
      invokeRestart("muffleWarning")
    }
  )
  list(value = value, warnings = warnings, failed = inherits(value, "failed"))
}

# A string's bytes for comparison: under a byte mode as stored,
# otherwise its UTF-8 text.
rx_bytes_of <- function(s, bytes_mode) {
  if (is.na(s)) {
    return(NULL)
  }
  if (!bytes_mode && Encoding(s) == "latin1") {
    return(rx_utf8(as.integer(charToRaw(s))))
  }
  charToRaw(s)
}

rx_show_raw <- function(b) {
  if (is.null(b)) {
    return("NA")
  }
  paste0("\"", paste(ifelse(b >= as.raw(0x20) & b < as.raw(0x7f) & b != as.raw(0x5c), rawToChar(b, multiple = TRUE), paste0("\\x", format(b))), collapse = ""), "\"")
}

# --- The checks ---------------------------------------------------------

# An input decoded for one harness: dialect "pcre", "ere" or "fixed".
rx_decode <- function(data, dialect) {
  rd <- rx_reader(data)
  head <- rd()
  icase <- head %% 4L == 0L
  pat_enc <- c("native", "UTF-8", "latin1", "bytes", "native", "native")[[(head %/% 4L) %% 6L + 1L]]
  nsub <- 1L + (head %/% 24L) %% 3L
  if (dialect == "fixed") {
    n <- 1L + rd() %% 4L
    cps <- vapply(seq_len(n), function(i) rx_char(rd()), 0)
    ast <- list(type = "cat", children = lapply(cps, function(cp) list(type = "lit", cp = cp)))
  } else {
    ast <- rx_pattern(rd, dialect)
  }
  ngroups <- if (dialect == "fixed") 0L else rx_ngroups(ast, dialect)
  parts <- rx_replacement(rd, if (dialect == "pcre") "pcre" else if (dialect == "ere") "tre" else "fixed", ngroups)
  subjects <- lapply(seq_len(nsub), function(i) rx_subject(rd))
  # one value per possible match for `regmatches<-`
  values <- vapply(seq_len(4L), function(i) intToUtf8(rx_char(rd())), "")
  list(
    dialect = dialect, icase = icase && dialect != "fixed", pat_enc = pat_enc, ast = ast,
    ngroups = ngroups, parts = parts, subjects = subjects, values = values
  )
}

rx_pattern_string <- function(input) {
  ast <- input$ast
  s <- if (input$dialect == "fixed") intToUtf8(vapply(ast$children, `[[`, 0, "cp")) else rx_render(ast, input$dialect)
  enc <- input$pat_enc
  cps <- utf8ToInt(s)
  if (enc == "latin1" && all(cps <= 0xff) && !any(cps >= 0x80 & cps < 0xa0)) {
    s <- rawToChar(as.raw(cps))
    Encoding(s) <- "latin1"
  } else if (enc %in% c("UTF-8", "bytes")) {
    Encoding(s) <- enc
  }
  s
}

rx_describe <- function(input) {
  pat <- rx_pattern_string(input)
  rep <- rx_render_replacement(input$parts, input$dialect == "fixed")
  subs <- vapply(input$subjects, function(s) if (s$enc == "NA") "NA" else paste0(rx_show_raw(s$raw), "[", s$enc, "]"), "")
  sprintf("pattern %s[%s] replacement %s subjects %s%s", rx_show_raw(charToRaw(pat)), Encoding(pat), rx_show_raw(charToRaw(enc2utf8(rep))),
    paste(subs, collapse = ", "), if (input$icase) " ignore.case" else "")
}

# The encoding class of a call, for the fingerprint: the marks of the
# inputs and useBytes.
rx_class <- function(input, useBytes) {
  x <- vapply(input$subjects, rx_string, "")
  marks <- Encoding(c(rx_pattern_string(input), x[!is.na(x)]))
  invalid <- any(vapply(input$subjects, function(s) s$enc == "invalid" && !rx_valid_utf8(s$raw), TRUE))
  nonascii <- !all(vapply(c(rx_pattern_string(input), x[!is.na(x)]), function(s) rx_is_ascii_raw(charToRaw(s)), TRUE))
  label <- if ("bytes" %in% marks) "bytes" else if (invalid) "invalid" else if ("latin1" %in% marks) "latin1" else if (nonascii) "UTF-8" else "ASCII"
  if (useBytes) paste(label, "useBytes") else label
}

# --- Running one input --------------------------------------------------

# Whether grep.c's \U and \L would change a backreference's UTF-8
# length: R_pcre_string_adj() converts the group into a stack buffer the
# size of the original bytes, so a longer result writes past it.
rx_case_grows <- function(input, works) {
  parts <- input$parts
  kinds <- vapply(parts, function(p) if (p$kind == "case") p$what else p$kind, "")
  # a \U or \L with a backreference after it
  on <- which(kinds %in% c("U", "L"))
  if (!length(on) || !any(kinds[seq.int(min(on), length(kinds))] == "ref")) {
    return(FALSE)
  }
  for (w in works) {
    if (is.null(w) || !length(w) || rx_is_ascii_raw(w)) next
    cps <- utf8ToInt(rawToChar(w))
    for (up in c(TRUE, FALSE)) {
      mapped <- oracle::c_wcase(cps, up)
      if (any(nchar(intToUtf8(mapped, multiple = TRUE), "bytes") > nchar(intToUtf8(cps, multiple = TRUE), "bytes"))) {
        return(TRUE)
      }
    }
  }
  FALSE
}

# Each check gives a list(fp, how, class, out, value, reference,
# documented): how is NULL when the check passed.
rx_result <- function(fp, ok, how, class, value = NULL, reference = NULL, documented = NULL) {
  list(fp = fp, how = if (!isTRUE(ok)) how, class = class, out = fp, value = value, reference = reference, documented = documented)
}

rx_same_bytes <- function(a, b) {
  if (is.null(a) || is.null(b)) {
    return(is.null(a) && is.null(b))
  }
  identical(as.raw(a), as.raw(b))
}

rx_same_list <- function(a, b) {
  length(a) == length(b) && all(vapply(seq_along(a), function(i) rx_same_bytes(a[[i]], b[[i]]), TRUE))
}

# engine: "perl", "tre" or "fixed". probe$jit: for perl, R's
# PCRE_use_JIT. variant: an emulation of a known defect (rx_variants()),
# which changes the reference.
rx_run <- function(input, useBytes, engine, probe = list(), variant = list()) {
  pat <- rx_pattern_string(input)
  fixed <- engine == "fixed"
  perl <- engine == "perl"
  rep <- rx_render_replacement(input$parts, fixed)
  x <- vapply(input$subjects, rx_string, "")
  names(x) <- NULL
  icase <- input$icase
  class <- rx_class(input, useBytes)
  mode <- rx_mode(c(pat, x), useBytes)
  mode_rep <- rx_mode(c(pat, rep, x), useBytes)
  results <- list()
  add <- function(r) results[[length(results) + 1L]] <<- r

  # TRE's character classes, ranges and caseless matching outside ASCII
  # depend on the platform's tables (?regex, and ?grep's Note: "the
  # implementation of character classes (except [:digit:] and
  # [:xdigit:])" is platform-dependent): such inputs are not judged.
  feats <- rx_features(input$ast)
  nonascii_any <- !all(vapply(c(pat, x[!is.na(x)]), function(s) rx_is_ascii_raw(charToRaw(s)), TRUE))
  if (engine == "tre" && nonascii_any && (icase || any(c("posix", "range") %in% feats))) {
    add(rx_result("tre", TRUE, NULL, class, documented = "?regex: classes, ranges and case outside ASCII"))
    return(results)
  }

  # The matcher for a mode, on the pattern as R sees it there.
  matcher_for <- function(m) {
    utf8 <- !m$bytes
    pw <- rx_work(pat, m$bytes)
    if (is.null(pw)) {
      return(NULL)
    }
    if (fixed) {
      return(list(find = rx_fixed_matcher(pw), utf8 = utf8, chars = utf8))
    }
    f <- 0L
    if (utf8) f <- f + oracle::pcre_flags[["utf"]] else f <- f + oracle::pcre_flags[["locale_tables"]]
    if (icase) f <- f + oracle::pcre_flags[["caseless"]]
    if (engine == "tre") {
      f <- f + oracle::pcre_flags[["dfa"]] + oracle::pcre_flags[["dotall"]] + oracle::pcre_flags[["dollar_endonly"]]
      ast <- input$ast
      if (isTRUE(variant$anchors)) ast <- rx_tre_whole(ast)$ast
      if (!is.null(variant$brackets)) ast <- rx_tre_brackets(ast, icase, variant$brackets, if (utf8) 0x10ffff else 0xff) %||% ast
      dfa <- rx_render_dfa(ast)
      pw <- if (Encoding(pat) == "latin1") as.raw(utf8ToInt(dfa)) else charToRaw(dfa)
      if (utf8 && Encoding(pat) == "latin1") pw <- charToRaw(dfa)
    }
    list(find = rx_pcre_matcher(pw, f), utf8 = utf8, chars = utf8, flags = f, pw = pw)
  }
  mt <- matcher_for(mode)
  mt_rep <- matcher_for(mode_rep)
  # strsplit() has no ignore.case
  mt_split <- local({
    icase <- FALSE
    environment(matcher_for) <- environment()
    matcher_for(mode)
  })
  compiles <- function(mt) {
    if (is.null(mt)) {
      return(FALSE)
    }
    if (fixed) {
      return(TRUE)
    }
    r <- oracle::pcre_match(mt$pw, raw(), 0L, mt$flags)
    r[[1L]] != -2L
  }
  ok_pat <- compiles(mt)
  works <- lapply(x, rx_work, bytes_mode = mode$bytes)
  works_rep <- lapply(x, rx_work, bytes_mode = mode_rep$bytes)
  invalid <- vapply(seq_along(x), function(i) !is.na(x[[i]]) && is.null(works[[i]]), TRUE)
  invalid_rep <- vapply(seq_along(x), function(i) !is.na(x[[i]]) && is.null(works_rep[[i]]), TRUE)

  args <- list(ignore.case = icase, perl = perl, fixed = fixed, useBytes = useBytes)
  call_r <- function(f, ...) {
    jit <- probe$jit %||% TRUE
    old <- options(PCRE_use_JIT = jit)
    on.exit(options(old))
    a <- args[intersect(names(args), names(formals(f)))]
    rx_call(do.call(f, c(list(...), a)))
  }
  if (fixed) args$ignore.case <- FALSE
  fp <- function(fn, aspect) paste(fn, aspect, sep = ": ")

  # A pattern R must refuse: every function fails.
  if (!ok_pat) {
    r <- call_r(grepl, pat, x)
    add(rx_result(fp("grepl", "compile"), r$failed, "accepts a pattern the oracle refuses", class))
    return(results)
  }

  gave_up <- FALSE
  expect <- function(expr) {
    tryCatch(expr, rx_oracle_gave_up = function(e) {
      gave_up <<- TRUE
      NULL
    })
  }

  # grepl -------------------------------------------------------------
  r <- call_r(grepl, pat, x)
  e <- expect(vapply(seq_along(x), function(i) {
    w <- works[[i]]
    !is.null(w) && !is.null(mt$find(w, 0L))
  }, TRUE))
  if (!gave_up) {
    add(rx_result(fp("grepl", if (r$failed) "error" else "value"), !r$failed && identical(r$value, e), "differs", class, r$value, e))
    if (!r$failed) add(rx_result(fp("grepl", "warning"), (length(r$warnings) > 0L) == any(invalid), if (any(invalid)) "no warning for an invalid input" else "a warning", class))
  }

  # regexpr and regexec(perl = TRUE) ----------------------------------
  names_ <- if (perl) oracle::pcre_info(mt$pw, mt$flags)$names else character()
  ng <- length(names_)
  first_match <- function(i) {
    w <- works[[i]]
    if (is.na(x[[i]])) {
      return(list(na = TRUE))
    }
    if (is.null(w)) {
      return(list(invalid = TRUE))
    }
    m <- mt$find(w, 0L)
    if (is.null(m)) {
      return(list(none = TRUE))
    }
    rx_match_record(w, m, mt$chars)
  }
  gave_up <- FALSE
  fm <- expect(lapply(seq_along(x), first_match))
  if (!gave_up) {
    r <- call_r(regexpr, pat, x)
    st <- vapply(fm, function(f) if (isTRUE(f$na)) NA_integer_ else if (!is.null(f$start)) f$start[[1L]] else -1L, 0L)
    ln <- vapply(fm, function(f) if (isTRUE(f$na)) NA_integer_ else if (!is.null(f$start)) f$length[[1L]] else -1L, 0L)
    if (r$failed) {
      add(rx_result(fp("regexpr", "error"), FALSE, "fails", class))
    } else {
      v <- r$value
      add(rx_result(fp("regexpr", "positions"), identical(as.integer(v), st), "differ", class, as.integer(v), st))
      add(rx_result(fp("regexpr", "lengths"), identical(attr(v, "match.length"), ln), "differ", class, attr(v, "match.length"), ln))
      want_attr <- if (mode$bytes) list(itype = mode$itype, ub = TRUE) else list(itype = NULL, ub = NULL)
      add(rx_result(fp("regexpr", "attributes"), identical(attr(v, "index.type"), want_attr$itype) && identical(attr(v, "useBytes"), want_attr$ub), "index.type or useBytes", class))
      if (perl && ng) {
        cs <- t(vapply(fm, function(f) if (isTRUE(f$na)) rep(NA_integer_, ng) else if (!is.null(f$start)) f$start[-1L] else rep(-1L, ng), integer(ng)))
        cl <- t(vapply(fm, function(f) if (isTRUE(f$na)) rep(NA_integer_, ng) else if (!is.null(f$start)) f$length[-1L] else rep(-1L, ng), integer(ng)))
        if (ng == 1L) {
          cs <- matrix(cs, ncol = 1L)
          cl <- matrix(cl, ncol = 1L)
        }
        got_s <- attr(v, "capture.start")
        got_l <- attr(v, "capture.length")
        inv <- vapply(fm, function(f) isTRUE(f$invalid), TRUE)
        # An invalid input's captures are left as NA (grep.c initialises
        # them so, PR#16484) or -1: either is taken.
        if (any(inv) && !is.null(got_s)) {
          got_s[inv, ] <- ifelse(is.na(got_s[inv, ]), -1L, got_s[inv, ])
          got_l[inv, ] <- ifelse(is.na(got_l[inv, ]), -1L, got_l[inv, ])
        }
        same <- !is.null(got_s) && identical(unname(got_s), unname(cs)) && identical(unname(got_l), unname(cl))
        add(rx_result(fp("regexpr", "captures"), same, "differ", class, list(got_s, got_l), list(cs, cl)))
        add(rx_result(fp("regexpr", "capture names"), identical(enc2utf8(attr(v, "capture.names") %||% character()), enc2utf8(names_)), "differ", class))
      }
    }
    # regexec
    r <- call_r(regexec, pat, x)
    if (!perl && any(invalid)) {
      # .Internal(regexec()) stops on an invalid input
      add(rx_result(fp("regexec", "error"), r$failed, "no error for an invalid input", class))
    } else if (r$failed) {
      add(rx_result(fp("regexec", "error"), FALSE, "fails", class))
    } else {
      ok_pos <- TRUE
      ok_len <- TRUE
      ok_n <- TRUE
      ok_attr <- TRUE
      for (i in seq_along(x)) {
        g <- r$value[[i]]
        f <- fm[[i]]
        want_s <- if (isTRUE(f$na)) NA_integer_ else if (!is.null(f$start)) f$start else -1L
        want_l <- if (isTRUE(f$na)) NA_integer_ else if (!is.null(f$start)) f$length else -1L
        if (engine == "perl") {
          ok_pos <- ok_pos && identical(unname(as.integer(g)), as.integer(want_s))
          ok_len <- ok_len && identical(unname(attr(g, "match.length")), as.integer(want_l))
        } else {
          ok_pos <- ok_pos && identical(as.integer(g)[1L], as.integer(want_s)[1L])
          ok_len <- ok_len && identical(attr(g, "match.length")[1L], as.integer(want_l)[1L])
          if (!is.null(f$start)) ok_n <- ok_n && length(g) == (if (fixed) 1L else input$ngroups + 1L)
        }
        if (!isTRUE(f$na)) {
          want_ub <- if (mode$bytes) TRUE
          want_it <- if (mode$bytes) mode$itype
          ok_attr <- ok_attr && identical(attr(g, "useBytes"), want_ub) && identical(attr(g, "index.type"), want_it)
        }
      }
      add(rx_result(fp("regexec", "positions"), ok_pos, "differ", class, lapply(r$value, as.integer), lapply(fm, `[[`, "start")))
      add(rx_result(fp("regexec", "lengths"), ok_len, "differ", class))
      add(rx_result(fp("regexec", "subexpressions"), ok_n, "not one per group", class))
      add(rx_result(fp("regexec", "attributes"), ok_attr, "index.type or useBytes", class))
    }
  }

  # gregexpr and `regmatches<-` ----------------------------------------
  gave_up <- FALSE
  gm <- expect(lapply(seq_along(x), function(i) {
    w <- works[[i]]
    if (is.na(x[[i]]) || is.null(w)) {
      return(NULL)
    }
    rx_model_gregexpr(w, mt$find, mt$chars, mt$utf8, substring = engine == "tre", empty_none = isTRUE(variant$tre_empty))
  }))
  if (!gave_up) {
    r <- call_r(gregexpr, pat, x)
    if (r$failed) {
      add(rx_result(fp("gregexpr", "error"), FALSE, "fails", class))
    } else {
      ok_pos <- TRUE
      ok_len <- TRUE
      ok_attr <- TRUE
      ok_cap <- TRUE
      for (i in seq_along(x)) {
        g <- r$value[[i]]
        ms <- gm[[i]]
        if (is.na(x[[i]])) {
          ok_pos <- ok_pos && identical(as.integer(g), NA_integer_)
          next
        }
        want_s <- if (length(ms)) vapply(ms, function(m) m$start[[1L]], 0L) else -1L
        want_l <- if (length(ms)) vapply(ms, function(m) m$length[[1L]], 0L) else -1L
        ok_pos <- ok_pos && identical(as.integer(g), want_s)
        ok_len <- ok_len && identical(attr(g, "match.length"), want_l)
        if (!invalid[[i]]) {
          ok_attr <- ok_attr && identical(attr(g, "useBytes"), if (mode$bytes) TRUE) && identical(attr(g, "index.type"), if (mode$bytes) mode$itype)
          if (perl && ng) {
            cs <- if (length(ms)) t(vapply(ms, function(m) m$start[-1L], integer(ng))) else matrix(-1L, 1L, ng)
            cl <- if (length(ms)) t(vapply(ms, function(m) m$length[-1L], integer(ng))) else matrix(-1L, 1L, ng)
            if (ng == 1L && length(ms)) {
              cs <- matrix(cs, ncol = 1L)
              cl <- matrix(cl, ncol = 1L)
            }
            ok_cap <- ok_cap && identical(unname(attr(g, "capture.start")), unname(cs)) && identical(unname(attr(g, "capture.length")), unname(cl))
          }
        }
      }
      # grep.c's R_pcre2_gregexpr() steps one byte past an empty
      # match, which in UTF-8 can be inside a character: PCRE2 then
      # finds empty matches there that the model has not (rbugs-NN).
      # They get an aspect of their own.
      # The sign: R gives what grep.c's loop gives with its one-byte
      # step, which PCRE2 reproduces when told not to check the offset.
      repeated <- !ok_pos && perl && mt$utf8 && isTRUE(tryCatch({
        bug_find <- rx_pcre_matcher(mt$pw, mt$flags + oracle::pcre_flags[["no_utf_check"]])
        all(vapply(seq_along(x), function(i) {
          g <- r$value[[i]]
          w <- works[[i]]
          if (is.na(x[[i]]) || is.null(w)) {
            return(TRUE)
          }
          ms <- rx_model_gregexpr(w, bug_find, mt$chars, mt$utf8, byte_step = TRUE)
          want_s <- if (length(ms)) vapply(ms, function(m) m$start[[1L]], 0L) else -1L
          identical(as.integer(g), want_s)
        }, TRUE))
      }, rx_oracle_gave_up = function(e) FALSE))
      how_g <- if (repeated) "after an empty match the search restarts inside a character" else "differ"
      add(rx_result(fp("gregexpr", "positions"), ok_pos, how_g, class, lapply(r$value, as.integer), lapply(gm, function(ms) vapply(ms, function(m) m$start[[1L]], 0L))))
      add(rx_result(fp("gregexpr", "lengths"), ok_len || repeated, "differ", class))
      add(rx_result(fp("gregexpr", "attributes"), ok_attr, "index.type or useBytes", class))
      if (perl && ng) add(rx_result(fp("gregexpr", "captures"), ok_cap || repeated, "differ", class))

      # `regmatches<-` with gregexpr()'s matches: the text between the
      # matches, with the values in their place, in order. An invalid
      # input is not tried (substring() of it is not defined), nor is NA,
      # which has no matches to replace.
      if (!any(invalid)) {
        bytes_index <- identical(mode$itype, "bytes")
        vals <- lapply(seq_along(x), function(i) {
          k <- length(gm[[i]])
          if (k) rep_len(input$values, k) else character()
        })
        y <- x
        rr <- rx_call({
          regmatches(y, r$value) <- vals
          y
        })
        if (rr$failed) {
          add(rx_result(fp("regmatches<-", "error"), FALSE, if (repeated) "fails after gregexpr's restart inside a character" else "fails", class))
        } else {
          ok <- TRUE
          ok_na <- TRUE
          for (i in seq_along(x)) {
            got <- rx_bytes_of(rr$value[[i]], mode$bytes || bytes_index)
            if (is.na(x[[i]])) {
              ok_na <- ok_na && is.null(got)
              next
            }
            w <- rx_work(x[[i]], mode$bytes || bytes_index)
            ms <- gm[[i]]
            want <- raw()
            pos <- 0L
            to_bytes <- function(cpos) {
              # a 1-based position in R's units to a 0-based byte offset
              if (!mt$chars) {
                return(cpos - 1L)
              }
              starts <- which((as.integer(w) %/% 64L) != 2L) - 1L
              c(starts, length(w))[[cpos]]
            }
            for (j in seq_along(ms)) {
              s0 <- to_bytes(ms[[j]]$start[[1L]])
              e0 <- to_bytes(ms[[j]]$start[[1L]] + ms[[j]]$length[[1L]])
              want <- c(want, rx_slice(w, pos, s0), charToRaw(enc2utf8(vals[[i]][[j]])))
              pos <- e0
            }
            want <- c(want, rx_slice(w, pos, length(w)))
            ok <- ok && rx_same_bytes(got, want)
          }
          add(rx_result(fp("regmatches<-", "value"), ok, if (repeated) "differs after gregexpr's restart inside a character" else "differs", class, rr$value, NULL))
          # the class of the input does not matter here
          add(rx_result(fp("regmatches<-", "NA"), ok_na, "an NA element becomes \"NA\"", "any"))
        }
      }
    }
  }

  # sub and gsub -------------------------------------------------------
  for (global in c(FALSE, TRUE)) {
    fn <- if (global) "gsub" else "sub"
    if (perl && !mode_rep$bytes && isTRUE(probe$case_overflow) && rx_case_grows(input, works_rep)) {
      add(rx_result(fp(fn, "not run"), FALSE, "\\U or \\L lengthens a backreference, which overflows R's buffer", class))
      next
    }
    gave_up <- FALSE
    adj_doc <- rx_adjuster(input$parts, perl, !mode_rep$bytes, literal_case = TRUE)
    adj_r <- rx_adjuster(input$parts, perl, !mode_rep$bytes, literal_case = FALSE)
    model <- function(adj) {
      lapply(seq_along(x), function(i) {
        w <- works_rep[[i]]
        if (is.na(x[[i]]) || is.null(w)) {
          return(NULL)
        }
        rx_model_sub(w, mt_rep$find, adj, global, mt_rep$utf8, substring = engine == "tre")
      })
    }
    want_doc <- expect(model(adj_doc))
    want_r <- if (!gave_up) expect(model(adj_r))
    if (gave_up) next
    r <- call_r(if (global) gsub else sub, pat, rep, x)
    if (any(invalid_rep)) {
      add(rx_result(fp(fn, "error"), r$failed, "no error for an invalid input", class))
      next
    }
    if (r$failed) {
      add(rx_result(fp(fn, "error"), FALSE, "fails", class))
      next
    }
    got <- lapply(r$value, rx_bytes_of, bytes_mode = mode_rep$bytes)
    full <- function(want) lapply(seq_along(x), function(i) if (is.na(x[[i]])) NULL else want[[i]] %||% works_rep[[i]])
    same_doc <- rx_same_list(got, full(want_doc))
    same_r <- rx_same_list(got, full(want_r))
    if (!same_doc && same_r) {
      add(rx_result(fp(fn, "\\U and \\L leave the replacement's own text"), FALSE, "as ?sub does not say", class))
    } else {
      add(rx_result(fp(fn, "value"), same_doc, "differs", class, r$value, lapply(full(want_doc), function(b) if (is.null(b)) NA_character_ else rawToChar(b))))
    }
    # ?sub, Value: what is not substituted is returned unchanged, with
    # its encoding, unless useBytes; a substituted element is "bytes" if
    # any input is; otherwise a result is valid in its declared encoding,
    # unless useBytes = TRUE was given.
    ok_unchanged <- TRUE
    ok_bytes <- TRUE
    ok_valid <- TRUE
    for (i in seq_along(x)) {
      s <- r$value[[i]]
      if (is.na(x[[i]])) next
      substituted <- !is.null(want_r[[i]])
      if (!substituted && !useBytes && !mode_rep$any_bytes) {
        ok_unchanged <- ok_unchanged && identical(s, x[[i]]) && identical(Encoding(s), Encoding(x[[i]]))
      }
      if (substituted && mode_rep$any_bytes && !rx_is_ascii_raw(charToRaw(s))) ok_bytes <- ok_bytes && Encoding(s) == "bytes"
      if (!useBytes && !mode_rep$any_bytes && Encoding(s) %in% c("unknown", "UTF-8")) ok_valid <- ok_valid && rx_valid_utf8(charToRaw(s))
    }
    add(rx_result(fp(fn, "encoding mark"), ok_unchanged && ok_bytes && ok_valid,
      if (!ok_unchanged) "an unsubstituted element changed" else if (!ok_bytes) "not \"bytes\"" else "invalid in its encoding", class))
  }

  # strsplit -----------------------------------------------------------
  gave_up <- FALSE
  want <- expect(lapply(seq_along(x), function(i) {
    w <- works[[i]]
    if (is.na(x[[i]]) || is.null(w)) {
      return(NULL)
    }
    token <- if (isTRUE(variant$tre_token) && mt_split$utf8) {
      # grep.c's do_strsplit(), TRE in wide characters: the piece for an
      # empty match is mkCharWLenASCII(wpt, rm_so = 0): "" when the
      # string and the pattern are ASCII, else the character if its
      # UTF-8 fits the 4 bytes wcstoutf8() is given with its NUL.
      ascii <- rx_is_ascii_raw(w) && rx_is_ascii_raw(charToRaw(pat))
      function(ch) if (ascii || length(ch) >= 4L) raw() else ch
    }
    rx_model_strsplit(w, mt_split$find, mt_split$utf8, token)
  }))
  if (!gave_up) {
    r <- call_r(strsplit, x, pat)
    if (r$failed) {
      add(rx_result(fp("strsplit", "error"), FALSE, "fails", class))
    } else {
      ok <- TRUE
      ok_mark <- TRUE
      for (i in seq_along(x)) {
        g <- r$value[[i]]
        if (is.na(x[[i]]) || invalid[[i]]) {
          ok <- ok && identical(g, NA_character_)
          next
        }
        ok <- ok && length(g) == length(want[[i]]) && rx_same_list(lapply(g, rx_bytes_of, bytes_mode = mode$bytes), want[[i]])
        # ?strsplit, Value: with a UTF-8 or latin1 input, or perl = TRUE
        # without useBytes, every non-ASCII piece is declared UTF-8.
        if (!mode$bytes && (mode$any_marked || perl)) {
          for (s in g) if (!rx_is_ascii_raw(charToRaw(s))) ok_mark <- ok_mark && Encoding(s) == "UTF-8"
        }
      }
      add(rx_result(fp("strsplit", "value"), ok, "differs", class, r$value, want))
      add(rx_result(fp("strsplit", "warning"), (length(r$warnings) > 0L) == any(invalid), if (any(invalid)) "no warning for an invalid input" else "a warning", class))
      add(rx_result(fp("strsplit", "encoding mark"), ok_mark, "a non-ASCII piece is not declared UTF-8", class))
    }
  }
  results
}

# The emulations of known defects that could explain a failure of this
# input: each is a list(label, variant), tried alone, then two and three
# together.
rx_variants <- function(input, engine, failed_fps) {
  atoms <- list()
  if (engine != "tre") {
    return(atoms)
  }
  ast <- input$ast
  if (rx_tre_whole(ast)$flag) atoms$anchors <- list(label = "a nullable subexpression keeps only its first branch's anchors", variant = list(anchors = TRUE))
  for (ties in c("first", "last")) {
    hit <- FALSE
    for (ic in unique(c(input$icase, FALSE))) for (top in c(0x10ffff, 0xff)) hit <- hit || !is.null(rx_tre_brackets(ast, ic, ties, top))
    if (hit) atoms[[paste0("brackets_", ties)]] <- list(label = "a negated bracket with overlapping items matches some of them", variant = list(brackets = ties))
  }
  empty <- any(vapply(input$subjects, function(s) s$enc != "NA" && !length(s$raw), TRUE))
  if (empty && any(startsWith(failed_fps, "gregexpr") | startsWith(failed_fps, "regmatches<-"))) {
    atoms$empty <- list(label = "an empty string has no empty match", variant = list(tre_empty = TRUE))
  }
  if ("strsplit: value" %in% failed_fps) atoms$token <- list(label = "an empty match gives an empty piece", variant = list(tre_token = TRUE))
  out <- list()
  for (k in seq_len(min(3L, length(atoms)))) {
    for (set in utils::combn(names(atoms), k, simplify = FALSE)) {
      if (sum(startsWith(set, "brackets_")) > 1L) next
      out[[length(out) + 1L]] <- list(
        label = paste(unique(vapply(atoms[set], `[[`, "", "label")), collapse = "; "),
        variant = do.call(c, unname(lapply(atoms[set], `[[`, "variant")))
      )
    }
  }
  out
}

# Relabels the failures that an emulation of a known defect accounts
# for: the check passes when the reference is what the defect gives. A
# function's error counts as accounted for when, under the emulation,
# none of that function's checks fails.
rx_explain <- function(input, useBytes, engine, probe, results) {
  failing <- which(!vapply(results, function(r) is.null(r$how), TRUE))
  if (!length(failing)) {
    return(results)
  }
  fps <- vapply(results[failing], `[[`, "", "fp")
  fn_of <- function(fp) sub(": .*", "", fp)
  for (v in rx_variants(input, engine, fps)) {
    if (!length(failing)) break
    again <- tryCatch(rx_run(input, useBytes, engine, probe, v$variant), error = function(e) NULL)
    if (is.null(again)) next
    ok <- vapply(again, function(r) is.null(r$how), TRUE)
    again_fps <- vapply(again, `[[`, "", "fp")
    for (i in failing) {
      fp <- results[[i]]$fp
      fn <- fn_of(fp)
      clean <- endsWith(fp, ": error") && any(fn_of(again_fps) == fn) && all(ok[fn_of(again_fps) == fn])
      if (fp %in% again_fps[ok] || clean) {
        results[[i]]$how <- v$label
        failing <- setdiff(failing, i)
      }
    }
  }
  results
}

# Reports the failed checks as one check_failure, after hashing each
# output for the platform comparison (harnesses/lib/platform.R).
rx_report <- function(results) {
  failed <- character()
  for (o in results) {
    if (!is.null(o$value) || !is.null(o$documented)) {
      args <- list(o$out, o$value, check = o$fp, documented = o$documented, class = o$class)
      if (!is.null(o$reference)) args$reference <- o$reference
      do.call(platform_output, args)
    }
    if (!is.null(o$how)) failed <- c(failed, paste(o$fp, o$how, o$class, sep = ": "))
  }
  if (length(failed)) {
    stop(errorCondition(paste(unique(failed), collapse = "\n"), class = "check_failure"))
  }
  invisible()
}
