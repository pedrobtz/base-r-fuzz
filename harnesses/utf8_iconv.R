# Target: iconv() from UTF-8 to UTF-8, UTF-16LE, UTF-32LE and latin1,
# with and without sub =, the round trips through UTF-16LE and UTF-32LE,
# iconv() from latin1, and enc2utf8()/enc2native(), over arbitrary bytes.
#
# Oracle: the strict decoder and the encoders in the oracle package
# (Unicode 16.0, Tables 3-6 and 3-7), and what ?iconv and ?Encoding say:
#   - ?iconv: elements "which cannot be converted (perhaps because they
#     are invalid or because they cannot be represented in the target
#     encoding) will be returned as NA (or NULL for toRaw = TRUE) unless
#     sub is specified".
#   - ?iconv, sub: it replaces "any non-convertible bytes in the input";
#     "byte" gives "<xx>"; "Unicode" and "c99" give "<U+xxxx>" and
#     "\uxxxx" ("\Uxxxxxxxx" past the BMP) for a character that cannot be
#     represented. Note: "Using sub substitutes each non-convertible byte
#     in the input, so when converting from UTF-8 a non-convertible
#     character may be replaced by two or more bytes." The help does not
#     say what "Unicode" gives for bytes that are not UTF-8: as R-devel
#     does since r90659, this harness expects "<xx>" per byte, since such
#     bytes have no code point. The substitution is text, so in UTF-16LE
#     or UTF-32LE output it is expected in that encoding.
#   - ?Encoding: latin1-declared strings are "if possible interpreted as
#     per Windows codepage 1252 when converting to e.g. UTF-8", so
#     enc2utf8() maps 0x80..0x9F by CP1252 (the five bytes CP1252 leaves
#     undefined have their own class). iconv(from = "latin1") is
#     ISO 8859-1, every byte its own code point.
#   - ?Encoding: enc2utf8() and enc2native() convert "taking any marked
#     encoding into account"; in a UTF-8 locale an unmarked string is
#     already in the native encoding, UTF-8, so its bytes are kept, and
#     the result is marked as UTF-8 unless it is ASCII.
#
# The raw-vector checks (iconv(list(bytes), toRaw = TRUE)) run on every
# input, NUL bytes included. The character checks skip inputs with a NUL,
# which cannot be an R string.
#
# Platform differences that ?iconv documents are listed in `documented`
# below, per platform, and are not reported there. Every check runs on
# every input. Each failing check gives one line, "<check>: <what went
# wrong>: <input class>", never the value.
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
  stop("utf8_iconv needs a UTF-8 locale, not ", Sys.getlocale("LC_CTYPE"))
}

platform <- paste(
  switch(Sys.info()[["sysname"]], Darwin = "macos", Windows = "windows", Linux = "linux", tolower(Sys.info()[["sysname"]])),
  R.version$arch,
  sep = "-"
)

# Differences R documents as platform-dependent. A failing line is
# dropped when its platform, check and class match a row. Each row cites
# the help text that allows it.
documented <- list(
  # macOS 14's iconv (Citrus) passes UTF-8 surrogates and sequences past
  # U+10FFFF (and the old 5- and 6-byte forms) through to UTF-8, and
  # writes U+FFFD for them in UTF-16LE and UTF-32LE, rather than failing.
  # ?iconv: "Note that implementations of iconv typically do not do much
  # validity checking and will often mis-convert inputs which are invalid
  # in encoding from", and under Implementation Details: "Note that you
  # cannot rely on invalid inputs being detected"; the macOS 14
  # implementation "differs in significant ways" from GNU libiconv.
  list(
    platform = "macos-aarch64",
    check = "^iconv UTF-8>(UTF-8|UTF-16LE|UTF-32LE)( |$)",
    class = c("surrogate", "> U+10FFFF")
  ),
  # glibc's iconv passes the old 5- and 6-byte forms (RFC 2279) through
  # from UTF-8 to UTF-8. ?iconv, as above: invalid inputs are not
  # reliably detected.
  list(
    platform = "linux-x86_64",
    check = "^iconv UTF-8>UTF-8( |$)",
    class = "> U+10FFFF"
  ),
  # Windows gives the five bytes CP1252 leaves undefined (81, 8D, 8F, 90,
  # 9D) a character of their own rather than "<xx>". ?Encoding: "How such
  # characters are interpreted is system-dependent but as from R 3.5.0
  # they are if possible interpreted as per Windows codepage 1252".
  list(
    platform = c("windows-x86_64", "windows-aarch64"),
    check = "^enc2(utf8|native) \\[latin1\\]$",
    class = "CP1252 undefined"
  )
)

# Some characters latin1 cannot hold are converted rather than failing:
# win_iconv gives a "best fit" (U+01D3 to "U"), and glibc and macOS's
# iconv drop the tag characters U+E0000..U+E007F (they convert to
# nothing). ?iconv, Value: "If conversion fails for an element that
# element of the result is set to NA_character_. (NB: whether conversion
# fails is implementation-specific.)" So on these platforms a character
# that iconv() converts to latin1 on its own counts as representable, as
# what it converts to; everything else is checked as elsewhere.
best_fit <- platform %in% c(
  "windows-x86_64", "windows-aarch64", # best fit
  "linux-x86_64", "macos-aarch64" # tag characters dropped
)
best_fit_cache <- new.env()
best_fit_of <- function(cp) {
  key <- as.character(cp)
  if (!exists(key, envir = best_fit_cache, inherits = FALSE)) {
    r <- iconv(intToUtf8(cp), "UTF-8", "latin1", toRaw = TRUE)[[1L]]
    assign(key, r, envir = best_fit_cache)
  }
  get(key, envir = best_fit_cache, inherits = FALSE)
}

is_documented <- function(check, cls) {
  for (d in documented) {
    if (platform %in% d$platform && grepl(d$check, check) && cls %in% d$class) {
      return(TRUE)
    }
  }
  FALSE
}

# iconv(sub = "Unicode"/"c99") never returns on bytes it cannot name in
# R <= 4.6.x (PR#19207, fixed in R-devel r90659). Calling it would hang
# the run, since zufuzz has no per-input timeout in run-once mode
# (zufuzz#205), so a child R tries it once, with a time limit, and the result
# is cached per R build. Where it hangs, the inputs that could reach that
# path are not run and get one fingerprint saying so: ill-formed input,
# and U+FFFE and U+FFFF, which R's utf8toucs() rejects.
substitution_hangs <- local({
  key <- gsub("[^A-Za-z0-9]+", "-", paste(R.version.string, R.version$`svn rev`, R.version$platform))
  cache <- file.path(dirname(tempdir()), paste0("base-r-fuzz-iconv-probe-", key))
  if (file.exists(cache)) {
    readLines(cache) == "hangs"
  } else {
    probe <- tempfile(fileext = ".R")
    writeLines('invisible(iconv(rawToChar(as.raw(0xff)), "UTF-8", "UTF-8", sub = "Unicode"))', probe)
    status <- suppressWarnings(system2(
      file.path(R.home("bin"), "Rscript"), c("--vanilla", shQuote(probe)),
      stdout = FALSE, stderr = FALSE, timeout = 15
    ))
    status <- as.integer(status)
    if (!status %in% c(0L, 124L)) {
      stop("the iconv() probe failed to run, status ", status)
    }
    hangs <- status == 124L
    writeLines(if (hangs) "hangs" else "returns", cache)
    hangs
  }
})

# --- Expected output ----------------------------------------------------

targets <- c("UTF-8", "UTF-16LE", "UTF-32LE", "latin1")
raw_targets <- c("UTF-8", "latin1")

representable <- function(cp, to) !is.na(cp) & (to != "latin1" | cp <= 0xFF)

encode_cp <- function(cp, to) {
  if (to == "latin1") as.raw(cp) else utf_encode_string(cp, to)
}

# ASCII text in the target encoding.
encode_text <- function(text, to) {
  if (!nzchar(text)) {
    return(raw())
  }
  if (to %in% c("UTF-8", "latin1")) charToRaw(text) else utf_encode_string(utf8ToInt(text), to)
}

# What iconv(from = "UTF-8", to, sub) should give for the units of s;
# NULL when a unit cannot be converted and sub is NA.
expected <- function(data, s, to, sub = NA) {
  out <- vector("list", length(s$cp))
  for (u in seq_along(s$cp)) {
    cp <- s$cp[[u]]
    if (representable(cp, to)) {
      out[[u]] <- encode_cp(cp, to)
      next
    }
    if (best_fit && to == "latin1" && !is.na(cp) && !is.null(best_fit_of(cp))) {
      out[[u]] <- best_fit_of(cp)
      next
    }
    if (is.na(sub)) {
      return(NULL)
    }
    bytes <- as.integer(data[s$start[[u]] + seq_len(s$length[[u]]) - 1L])
    text <- if (sub == "byte" || (is.na(cp) && sub %in% c("Unicode", "c99"))) {
      sprintf("<%02x>", bytes)
    } else if (sub == "Unicode") {
      sprintf("<U+%04X>", cp)
    } else if (sub == "c99") {
      if (cp < 0x10000) sprintf("\\u%04x", cp) else sprintf("\\U%08x", cp)
    } else {
      rep(sub, length(bytes))
    }
    out[[u]] <- encode_text(paste(text, collapse = ""), to)
  }
  unlist(out) %||% raw()
}

# CP1252 for 0x80..0x9F (Unicode's MAPPINGS/VENDORS/MICSFT/WINDOWS/
# CP1252.TXT); NA where CP1252 has no character.
cp1252 <- c(
  0x20AC, NA, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021,
  0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, NA, 0x017D, NA,
  NA, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014,
  0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, NA, 0x017E, 0x0178
)

# enc2utf8() of latin1-declared bytes: CP1252 where it is defined, else
# "<xx>", as R's translation to UTF-8 gives for an unconvertible byte.
expected_cp1252 <- function(data) {
  b <- as.integer(data)
  unlist(lapply(b, function(x) {
    cp <- if (x >= 0x80 && x <= 0x9F) cp1252[[x - 0x7F]] else x
    if (is.na(cp)) charToRaw(sprintf("<%02x>", x)) else utf_encode_string(cp)
  })) %||% raw()
}

latin1_class <- function(data) {
  b <- as.integer(data)
  if (!length(b)) {
    return("empty")
  }
  if (any(b %in% c(0x81, 0x8D, 0x8F, 0x90, 0x9D))) {
    return("CP1252 undefined")
  }
  if (any(b >= 0x80 & b <= 0x9F)) {
    return("C1 80..9F")
  }
  if (any(b == 0)) {
    return("embedded NUL")
  }
  if (any(b >= 0xA0)) {
    return("Latin-1 A0..FF")
  }
  "ASCII"
}

# --- Checks -------------------------------------------------------------

attempt <- function(f) {
  tryCatch(f(), error = function(e) structure("error", class = "failed"))
}
failed <- function(x) inherits(x, "failed")

# What went wrong when got (a raw vector or NULL) should be want. input,
# when given, tells a failed conversion that returned its input apart.
compare_raw <- function(got, want, input = NULL) {
  if (failed(got)) {
    return("error")
  }
  if (is.null(want) && !is.null(input) && identical(got, input)) {
    return("input returned unchanged, should fail")
  }
  if (is.null(want) && !is.null(got)) {
    return("converted, should fail")
  }
  if (!is.null(want) && is.null(got)) {
    return("failed, should convert")
  }
  if (!identical(got, want)) {
    return("wrong bytes")
  }
  NULL
}

iconv_raw <- function(bytes, from, to, sub = NA) {
  attempt(function() iconv(list(bytes), from, to, sub = sub, toRaw = TRUE)[[1L]])
}

mark_of <- function(bytes) if (any(bytes >= as.raw(0x80))) "UTF-8" else "unknown"

# Compares a string result with the expected bytes and marking.
compare_string <- function(got, want) {
  if (failed(got)) {
    return("error")
  }
  if (!identical(charToRaw(got), want)) {
    return("wrong bytes")
  }
  if (!identical(Encoding(got), mark_of(want))) {
    return("wrong encoding mark")
  }
  NULL
}

subs <- list(
  "UTF-8" = c("?", "", "byte", "Unicode", "c99"),
  "latin1" = c("?", "", "byte", "Unicode", "c99"),
  "UTF-16LE" = c("?", "Unicode"),
  "UTF-32LE" = c("?", "Unicode")
)

test_one_input <- function(data) {
  s <- utf8_scan(data)
  valid <- all(s$why == "ok")
  cls <- utf8_class(data)
  has_nul <- any(data == as.raw(0L))
  fail <- character()
  add <- function(check, what, class = cls) {
    if (length(what) && !is_documented(check, class)) {
      fail <<- c(fail, paste(check, what, class, sep = ": "))
    }
  }
  # Records R's result for the platform comparison and returns it.
  rec <- function(check, got, want, class = cls) {
    platform_output(check, got,
      check = check, reference = want, class = class,
      documented = if (is_documented(check, class)) "the documented table (?iconv, ?Encoding)"
    )
    got
  }

  # From UTF-8, without sub: the string (toRaw = TRUE, since UTF-16LE
  # and UTF-32LE output has NULs), and the raw bytes, NULs included. The
  # raw input goes to two targets only: one to a Unicode form and one
  # that cannot represent most characters are enough to show how it
  # differs from the string.
  for (to in targets) {
    want <- expected(data, s, to)
    if (!has_nul) {
      got <- attempt(function() iconv(rawToChar(data), "UTF-8", to, toRaw = TRUE)[[1L]])
      add(paste0("iconv UTF-8>", to), compare_raw(rec(paste0("iconv UTF-8>", to), got, want), want))
    }
    if (to %in% raw_targets) {
      add(paste0("iconv UTF-8>", to, " [raw input]"), compare_raw(rec(paste0("iconv UTF-8>", to, " [raw input]"), iconv_raw(data, "UTF-8", to), want), want, data))
    }
  }

  # With sub, on the string.
  if (!has_nul) {
    x <- rawToChar(data)
    for (to in targets) {
      for (sub in subs[[to]]) {
        check <- sprintf("iconv UTF-8>%s sub=%s", to, if (nzchar(sub)) sub else "\"\"")
        if (substitution_hangs && sub %in% c("Unicode", "c99") &&
          (!valid || any(s$cp %in% c(0xFFFE, 0xFFFF)))) {
          fail <- c(fail, "iconv sub=Unicode/c99: not run: never returns in this R (PR#19207)")
          next
        }
        got <- attempt(function() iconv(x, "UTF-8", to, sub = sub, toRaw = TRUE)[[1L]])
        want_sub <- expected(data, s, to, sub)
        add(check, compare_raw(rec(check, got, want_sub), want_sub))
      }
    }
  }

  # Round trips through UTF-16LE and UTF-32LE, and from the oracle's
  # UTF-16LE and UTF-32LE back to UTF-8.
  if (valid) {
    for (form in c("UTF-16LE", "UTF-32LE")) {
      there <- iconv_raw(data, "UTF-8", form)
      back <- if (failed(there) || is.null(there)) there else iconv_raw(there, form, "UTF-8")
      add(paste("iconv round trip via", form), compare_raw(rec(paste("iconv round trip via", form), back, data), data))
      add(paste0("iconv ", form, ">UTF-8"), compare_raw(iconv_raw(utf_encode_string(s$cp, form), form, "UTF-8"), data))
    }
  }

  # From latin1: every byte is a character.
  lcls <- latin1_class(data)
  add(
    "iconv latin1>UTF-8", compare_raw(rec("iconv latin1>UTF-8", iconv_raw(data, "latin1", "UTF-8"), utf_encode_string(as.integer(data)), lcls), utf_encode_string(as.integer(data))),
    lcls
  )

  if (!has_nul) {
    x <- rawToChar(data)
    xm <- x
    Encoding(xm) <- "UTF-8"
    xl <- x
    Encoding(xl) <- "latin1"
    add("enc2utf8", compare_string(rec("enc2utf8", attempt(function() enc2utf8(x)), data), data))
    add("enc2native", compare_string(rec("enc2native", attempt(function() enc2native(x)), data), data))
    add("enc2utf8 [marked]", compare_string(rec("enc2utf8 [marked]", attempt(function() enc2utf8(xm)), data), data))
    add("enc2native [marked]", compare_string(rec("enc2native [marked]", attempt(function() enc2native(xm)), data), data))
    want <- expected_cp1252(data)
    add("enc2utf8 [latin1]", compare_string(rec("enc2utf8 [latin1]", attempt(function() enc2utf8(xl)), want, lcls), want), lcls)
    add("enc2native [latin1]", compare_string(rec("enc2native [latin1]", attempt(function() enc2native(xl)), want, lcls), want), lcls)
  }

  if (length(fail)) {
    stop(errorCondition(paste(unique(fail), collapse = "\n"), class = "check_failure"))
  }
}

fuzz(platform_wrap(test_one_input), engine = "none")
