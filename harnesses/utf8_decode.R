# Target: R's own UTF-8 decoding of a string made from arbitrary bytes:
# validUTF8(), utf8ToInt(), nchar(type = "chars"/"bytes", allowNA =) and
# substr().
#
# Oracle: the strict decoder in the oracle package (Unicode 16.0,
# Table 3-7), which gives validity, code points and character counts.
# What R must do on ill-formed input is what its help pages say:
#   - ?utf8ToInt: "Invalid and NA inputs are mapped to NA output", and
#     surrogates "are regarded as invalid by utf8ToInt"; noncharacters
#     are valid (Corrigendum 9).
#   - ?nchar: with allowNA = TRUE an invalid element's number of
#     characters is NA; with allowNA = FALSE it is an error ("should NA
#     be returned for invalid multibyte strings ... (rather than throwing
#     an error)?"). type = "bytes" counts bytes whatever they are.
#   - ?substr says nothing about invalid input, so substr() is checked on
#     valid input only.
#
# Each check runs on the string as rawToChar() gives it (encoding
# "unknown", which is UTF-8 in a UTF-8 locale) and, when it is not ASCII,
# again with Encoding() set to "UTF-8" ("[marked]" in the fingerprint).
# Both must behave the same in a UTF-8 locale. An input with a NUL byte
# cannot be an R string, so this harness skips it; utf8_iconv covers NUL
# through raw input.
#
# Every check runs on every input. Each failing check gives one line,
# "<check>: <what went wrong>: <input class>", never the value.
library(zufuzz)
library(oracle)
# Stage 9: platform_output() and platform_wrap() (harnesses/lib/platform.R).
local({
  file_arg <- grep("^--file=", commandArgs(FALSE), value = TRUE)
  lib <- file.path(dirname(sub("^--file=", "", file_arg[1L])), "lib", "platform.R")
  if (!length(file_arg) || !file.exists(lib)) lib <- file.path("harnesses", "lib", "platform.R")
  sys.source(lib, envir = globalenv())
})


if (!isTRUE(l10n_info()[["UTF-8"]])) {
  stop("utf8_decode needs a UTF-8 locale, not ", Sys.getlocale("LC_CTYPE"))
}

# Calls f(); a condition becomes its class, so a check can tell an error
# from a value.
attempt <- function(f) {
  tryCatch(f(), error = function(e) structure("error", class = "failed"))
}
failed <- function(x) inherits(x, "failed")

check_string <- function(x, s, valid, tag) {
  cps <- s$cp
  n_chars <- length(cps)
  fail <- character()
  add <- function(check, what) fail <<- c(fail, paste0(check, tag, ": ", what))
  out <- function(check, value) platform_output(paste0(check, tag), value, check = paste0(check, tag))

  v <- attempt(function() validUTF8(x))
  out("validUTF8", v)
  if (failed(v)) {
    add("validUTF8", "error")
  } else if (!identical(v, valid)) {
    add("validUTF8", if (valid) "rejects valid" else "accepts invalid")
  }

  u <- attempt(function() utf8ToInt(x))
  out("utf8ToInt", u)
  if (failed(u)) {
    add("utf8ToInt", "error")
  } else if (valid && !identical(u, cps)) {
    add("utf8ToInt", "wrong code points")
  } else if (!valid && !identical(u, NA_integer_)) {
    add("utf8ToInt", "invalid not NA")
  }

  b <- attempt(function() nchar(x, type = "bytes"))
  out("nchar bytes", b)
  if (failed(b) || !identical(b, length(charToRaw(x)))) {
    add("nchar bytes", if (failed(b)) "error" else "wrong count")
  }

  ca <- attempt(function() nchar(x, type = "chars", allowNA = TRUE))
  out("nchar chars allowNA", ca)
  if (failed(ca)) {
    add("nchar chars allowNA", "error")
  } else if (valid && !identical(ca, n_chars)) {
    add("nchar chars allowNA", "wrong count")
  } else if (!valid && !identical(ca, NA_integer_)) {
    add("nchar chars allowNA", "invalid not NA")
  }

  c0 <- attempt(function() nchar(x, type = "chars"))
  out("nchar chars", c0)
  if (valid && failed(c0)) {
    add("nchar chars", "error on valid")
  } else if (valid && !identical(c0, n_chars)) {
    add("nchar chars", "wrong count")
  } else if (!valid && !failed(c0)) {
    add("nchar chars", "invalid no error")
  }

  if (valid && n_chars) {
    # Every one-character substring, every prefix and every suffix, in
    # three vectorised calls.
    i <- seq_len(n_chars)
    chars <- oracle::utf_encode(cps)
    want_one <- chars
    want_prefix <- lapply(i, function(k) unlist(chars[seq_len(k)]))
    want_suffix <- lapply(i, function(k) unlist(chars[k:n_chars]))
    got <- attempt(function() {
      list(
        one = substr(rep(x, n_chars), i, i),
        prefix = substr(rep(x, n_chars), 1L, i),
        suffix = substr(rep(x, n_chars), i, n_chars + 2L)
      )
    })
    out("substr", got)
    if (failed(got)) {
      add("substr", "error on valid")
    } else {
      same <- function(got, want) {
        identical(lapply(got, charToRaw), want)
      }
      if (!same(got$one, want_one) || !same(got$prefix, want_prefix) ||
        !same(got$suffix, want_suffix)) {
        add("substr", "wrong substring")
      }
      # ?substr: "Elements of x ... with a declared encoding ... will be
      # returned with the same encoding" (ASCII is never marked).
      res <- c(got$one, got$prefix, got$suffix)
      non_ascii <- vapply(res, function(r) any(charToRaw(r) >= as.raw(0x80)), NA, USE.NAMES = FALSE)
      enc_want <- ifelse(non_ascii, Encoding(x), "unknown")
      if (!identical(Encoding(res), enc_want)) {
        add("substr", "wrong encoding mark")
      }
    }
    if (!identical(attempt(function() substr(x, n_chars + 1L, n_chars + 5L)), "")) {
      add("substr", "start past the end not empty")
    }
  }
  fail
}

test_one_input <- function(data) {
  if (any(data == as.raw(0L))) {
    return(invisible())
  }
  s <- utf8_scan(data)
  valid <- all(s$why == "ok")
  x <- rawToChar(data)
  fail <- check_string(x, s, valid, "")
  if (any(data >= as.raw(0x80))) {
    xm <- x
    Encoding(xm) <- "UTF-8"
    fail <- c(fail, check_string(xm, s, valid, " [marked]"))
  }
  if (length(fail)) {
    stop(errorCondition(
      paste(fail, utf8_class(data), sep = ": ", collapse = "\n"),
      class = "check_failure"
    ))
  }
}

fuzz(platform_wrap(test_one_input), engine = "none")
