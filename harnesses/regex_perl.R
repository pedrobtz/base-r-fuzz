# Target: grepl(), regexpr(), gregexpr(), regexec(), sub(), gsub(),
# strsplit() and `regmatches<-` with perl = TRUE (src/main/grep.c,
# src/library/base/R/grep.R), with useBytes = FALSE and TRUE, on
# generated patterns (literals, '.', classes with ranges, POSIX classes
# and \d \w \s, groups, named groups, non-capturing groups, alternation,
# greedy, lazy and possessive quantifiers, ^ $ \b \B, lookahead,
# lookbehind and backreferences) and subjects in every encoding R marks:
# unmarked, UTF-8, latin1, "bytes", and unmarked bytes that are not
# UTF-8; plus ignore.case, and replacements with \1 to \9, \U, \L and \E.
#
# Oracle: PCRE2 called directly (oracle::pcre_match(), the interpreter,
# never the JIT), with the options ?regex documents: UTF mode unless
# useBytes is given or forced (an input marked "bytes", or all inputs
# ASCII), the C library's character tables otherwise (grep.c's
# pcre2_maketables()), PCRE2_CASELESS for ignore.case. The functions are
# built on it in harnesses/lib/regex.R:
#   - positions and lengths in characters, or in bytes under useBytes
#     (?regexpr, Value), with index.type and useBytes attributes;
#   - capture.start, capture.length and capture.names for every group;
#     an unset group is start 0, length 0, as grep.c gives it;
#   - gregexpr: disjoint matches; after an empty match the search moves
#     on by one character, and none is tried at the end of the string;
#   - sub and gsub: grep.c's loop (an empty match where the previous one
#     ended is not replaced, as in sed; Perl and PCRE2's own substitute
#     would replace it, so they are not the model), \1 to \9 (an unset
#     or missing group is ""), \U and \L converting by the C library's
#     towupper() and towlower() in UTF-8 mode, ASCII letters only in a
#     byte mode;
#   - strsplit: ?strsplit's algorithm;
#   - `regmatches<-`: the text between gregexpr()'s matches with the
#     values in their place;
#   - invalid input: a warning and no match (grepl, regexpr, gregexpr),
#     NA (strsplit), an error (sub, gsub) (?grep: "Invalid inputs in the
#     current locale are warned about up to 5 times");
#   - the encoding marks ?sub and ?strsplit describe.
#
# Documented, so not reported:
#   - ?sub: "\U" and "\L" "convert the rest of the replacement"; R
#     converts only backreferences, which is a fingerprint of its own;
#   - ?grep: under useBytes = TRUE given explicitly the encoding mark of
#     a result is unspecified, and may be invalid;
#   - PCRE2 versions: ?regex, "individual PCRE versions may still differ
#     in behavior". R's PCRE2 is the system's on Linux and the one CRAN
#     builds with on macOS and Windows; the oracle's is the system's
#     (Homebrew on macOS, Rtools on Windows). A lookbehind holds
#     literals only, so its length is fixed in every version.
#
# When a check fails, the input runs again with options(PCRE_use_JIT =
# FALSE); a failure that goes away is marked "with the JIT only".
#
# A probe in a child R checks whether \U or \L on a backreference whose
# case mapping is longer in UTF-8 corrupts R's stack (grep.c's
# R_pcre_string_adj() converts into a buffer of the original length).
# Where it does, sub() and gsub() are not called on such inputs, which
# get the fingerprint "not run".
#
# Input (harnesses/regex_perl.gen.R): arbitrary bytes, read by
# rx_decode() in harnesses/lib/regex.R.
#
# Each failing check gives one line, "<function>: <aspect>: <how>:
# <class>": the class is the inputs' encodings (ASCII, UTF-8, latin1,
# bytes or invalid) and "useBytes" when it was given.

library(zufuzz)
library(oracle)

local({
  file_arg <- grep("^--file=", commandArgs(FALSE), value = TRUE)
  dir <- file.path(dirname(sub("^--file=", "", file_arg[1L])), "lib")
  if (!length(file_arg) || !file.exists(file.path(dir, "platform.R"))) dir <- file.path("harnesses", "lib")
  sys.source(file.path(dir, "platform.R"), envir = globalenv())
  sys.source(file.path(dir, "regex.R"), envir = globalenv())
})

if (!isTRUE(l10n_info()[["UTF-8"]])) {
  stop("regex_perl needs a UTF-8 locale, not ", Sys.getlocale("LC_CTYPE"))
}

# Whether \U on a backreference that grows in UTF-8 corrupts this R,
# tried once per R build in a child process.
case_overflow <- local({
  key <- gsub("[^A-Za-z0-9]+", "-", paste(R.version.string, R.version$`svn rev`, R.version$platform))
  cache <- file.path(dirname(tempdir()), paste0("base-r-fuzz-case-probe-", key))
  if (file.exists(cache)) {
    readLines(cache) == "overflows"
  } else {
    probe <- tempfile(fileext = ".R")
    writeLines(c(
      'x <- strrep("\\u0250", 40L)',
      'y <- gsub("(.+)", "\\\\U\\\\1", x, perl = TRUE)',
      'quit(status = if (identical(y, strrep("\\u2c6f", 40L))) 0L else 3L)'
    ), probe)
    status <- suppressWarnings(system2(
      file.path(R.home("bin"), "Rscript"), c("--vanilla", shQuote(probe)),
      stdout = FALSE, stderr = FALSE, timeout = 30
    ))
    overflows <- !identical(as.integer(status), 0L)
    writeLines(if (overflows) "overflows" else "fine", cache)
    overflows
  }
})

test_one_input <- function(data) {
  input <- rx_decode(data, "pcre")
  results <- list()
  for (ub in c(FALSE, TRUE)) {
    res <- rx_run(input, ub, "perl", list(case_overflow = case_overflow))
    if (any(vapply(res, function(o) !is.null(o$how), TRUE))) {
      again <- rx_run(input, ub, "perl", list(case_overflow = case_overflow, jit = FALSE))
      if (length(again) == length(res)) {
        for (i in seq_along(res)) {
          if (!is.null(res[[i]]$how) && is.null(again[[i]]$how) && identical(res[[i]]$fp, again[[i]]$fp)) {
            res[[i]]$how <- paste(res[[i]]$how, "with the JIT only")
          }
        }
      }
    }
    results <- c(results, res)
  }
  rx_report(results)
}

fuzz(platform_wrap(test_one_input), engine = "none")
