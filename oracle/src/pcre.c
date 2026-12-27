/* Stage 12: PCRE2 called directly, for the regular-expression harnesses.
 *
 * R's grep.c compiles a pattern with PCRE2 and walks the matches itself
 * (gregexpr, gsub, strsplit), converts byte offsets to characters and
 * builds the results. Here PCRE2 only answers one question: the first
 * match at or after a byte offset, with every capture group. The
 * harnesses (harnesses/lib/regex.R) build R's functions from that.
 *
 * The flags, as one integer:
 *   1   PCRE2_UTF (R's use_UTF8; R adds PCRE2_NO_UTF_CHECK, this
 *       does not, so an invalid subject is an error here, never UB)
 *   2   PCRE2_CASELESS
 *   4   PCRE2_NOTBOL
 *   8   leftmost-longest: pcre2_dfa_match(), which reports the longest
 *       of the matches at the first position where any starts (the
 *       POSIX rule for the whole match, for comparing with TRE)
 *   16  PCRE2_DOTALL (POSIX's '.' matches a newline)
 *   32  PCRE2_DOLLAR_ENDONLY (POSIX's '$' is the end only)
 *   64  character tables from the C library's current locale, as R
 *       makes them (pcre2_maketables()) when it does not use UTF mode
 *   128 PCRE2_NOTEMPTY_ATSTART
 *   256 PCRE2_ANCHORED
 *   512 PCRE2_NO_UTF_CHECK, only to reproduce what R does when it
 *       starts a match inside a character (rbugs-NN): PCRE2 does not
 *       define the result, so it is never a reference
 *
 * The JIT is never used: R uses it by default, so a difference between
 * the JIT and the interpreter shows up too.
 *
 * pcre_match() returns an integer vector: the status, then the byte
 * offsets of the whole match and of every capture group, start and
 * end, -1 for a group that is unset. The status is the number of pairs
 * PCRE2 set (at least 1) on a match, -1 for no match, -2 when the
 * pattern does not compile, -3 when the match failed otherwise (a
 * resource limit, or an invalid subject in UTF mode). */
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>
#include <wctype.h>

#ifndef PCRE2_CODE_UNIT_WIDTH
#define PCRE2_CODE_UNIT_WIDTH 8
#endif
#include <pcre2.h>

#include <R.h>
#include <Rinternals.h>

#define F_UTF 1
#define F_CASELESS 2
#define F_NOTBOL 4
#define F_DFA 8
#define F_DOTALL 16
#define F_DOLLAR_ENDONLY 32
#define F_LOCALE_TABLES 64
#define F_NOTEMPTY_ATSTART 128
#define F_ANCHORED 256
#define F_NO_UTF_CHECK 512

/* Small patterns on short subjects: a limit well below PCRE2's default
 * (10 million) keeps a pathological input from holding a harness, and
 * the harness skips an input where the oracle gives up. */
#define MATCH_LIMIT 2000000

static pcre2_code *compile(SEXP pattern, int flags, int *err, PCRE2_SIZE *erroff,
                           const uint8_t **tables) {
  uint32_t options = 0;
  pcre2_compile_context *cc = pcre2_compile_context_create(NULL);
  *tables = NULL;
  if (flags & F_UTF) options |= PCRE2_UTF;
  if (flags & F_CASELESS) options |= PCRE2_CASELESS;
  if (flags & F_DOTALL) options |= PCRE2_DOTALL;
  if (flags & F_DOLLAR_ENDONLY) options |= PCRE2_DOLLAR_ENDONLY;
  if ((flags & F_LOCALE_TABLES) && cc) {
    *tables = pcre2_maketables(NULL);
    if (*tables) pcre2_set_character_tables(cc, *tables);
  }
  pcre2_code *re = pcre2_compile((PCRE2_SPTR) RAW(pattern), (PCRE2_SIZE) XLENGTH(pattern),
                                 options, err, erroff, cc);
  if (cc) pcre2_compile_context_free(cc);
  return re;
}

static void free_tables(const uint8_t *tables) {
  /* pcre2_maketables() allocates with malloc() when given no general
   * context; pcre2_maketables_free() exists only from 10.34. */
  if (tables) free((void *) tables);
}

SEXP oracle_pcre_match(SEXP pattern, SEXP subject, SEXP offset, SEXP flags_) {
  if (TYPEOF(pattern) != RAWSXP || TYPEOF(subject) != RAWSXP) error("pattern and subject must be raw");
  int flags = asInteger(flags_);
  R_xlen_t start = (R_xlen_t) asInteger(offset);
  int err = 0;
  PCRE2_SIZE erroff = 0;
  const uint8_t *tables = NULL;
  pcre2_code *re = compile(pattern, flags, &err, &erroff, &tables);
  if (!re) {
    free_tables(tables);
    SEXP out = PROTECT(allocVector(INTSXP, 2));
    INTEGER(out)[0] = -2;
    INTEGER(out)[1] = (int) erroff;
    UNPROTECT(1);
    return out;
  }
  uint32_t ncap = 0;
  pcre2_pattern_info(re, PCRE2_INFO_CAPTURECOUNT, &ncap);
  pcre2_match_data *md = pcre2_match_data_create(ncap + 1, NULL);
  pcre2_match_context *mc = pcre2_match_context_create(NULL);
  if (!md || !mc) {
    if (md) pcre2_match_data_free(md);
    if (mc) pcre2_match_context_free(mc);
    pcre2_code_free(re);
    free_tables(tables);
    error("PCRE2 allocation failed");
  }
  pcre2_set_match_limit(mc, MATCH_LIMIT);
  uint32_t mopt = 0;
  if (flags & F_NOTBOL) mopt |= PCRE2_NOTBOL;
  if (flags & F_NOTEMPTY_ATSTART) mopt |= PCRE2_NOTEMPTY_ATSTART;
  if (flags & F_ANCHORED) mopt |= PCRE2_ANCHORED;
  if (flags & F_NO_UTF_CHECK) mopt |= PCRE2_NO_UTF_CHECK;
  PCRE2_SIZE len = (PCRE2_SIZE) XLENGTH(subject);
  /* RAW() of a zero-length vector is not a pointer to rely on. */
  static const uint8_t empty[1] = {0};
  PCRE2_SPTR subj = len ? (PCRE2_SPTR) RAW(subject) : (PCRE2_SPTR) empty;
  int rc;
  if (start < 0 || (PCRE2_SIZE) start > len) {
    rc = PCRE2_ERROR_BADOFFSET;
  } else if (flags & F_DFA) {
    int wscount = 1000;
    int *ws = NULL;
    for (;;) {
      ws = (int *) R_alloc((size_t) wscount, sizeof(int));
      rc = pcre2_dfa_match(re, subj, len, (PCRE2_SIZE) start, mopt, md, mc, ws, (PCRE2_SIZE) wscount);
      if (rc != PCRE2_ERROR_DFA_WSSIZE || wscount >= 1000000) break;
      wscount *= 10;
    }
  } else {
    rc = pcre2_match(re, subj, len, (PCRE2_SIZE) start, mopt, md, mc);
  }
  int npairs = (flags & F_DFA) ? 1 : (int) ncap + 1;
  SEXP out = PROTECT(allocVector(INTSXP, 1 + 2 * npairs));
  int *po = INTEGER(out);
  for (int i = 1; i <= 2 * npairs; i++) po[i] = -1;
  if (rc >= 0) {
    PCRE2_SIZE *ov = pcre2_get_ovector_pointer(md);
    /* rc 0 would mean the ovector was too small; it is not here. For
     * the DFA, rc is the number of matches found and pair 0 is the
     * longest. */
    po[0] = (flags & F_DFA) ? 1 : (rc ? rc : (int) ncap + 1);
    for (int i = 0; i < npairs; i++) {
      if (ov[2 * i] == PCRE2_UNSET) continue;
      po[1 + 2 * i] = (int) ov[2 * i];
      po[2 + 2 * i] = (int) ov[2 * i + 1];
    }
  } else if (rc == PCRE2_ERROR_NOMATCH) {
    po[0] = -1;
  } else {
    po[0] = -3;
  }
  pcre2_match_data_free(md);
  pcre2_match_context_free(mc);
  pcre2_code_free(re);
  free_tables(tables);
  UNPROTECT(1);
  return out;
}

/* list(error, capture_count, names): error is NULL or PCRE2's message
 * with the offset; names has one element per group, "" when unnamed. */
SEXP oracle_pcre_info(SEXP pattern, SEXP flags_) {
  if (TYPEOF(pattern) != RAWSXP) error("pattern must be raw");
  int flags = asInteger(flags_);
  int err = 0;
  PCRE2_SIZE erroff = 0;
  const uint8_t *tables = NULL;
  pcre2_code *re = compile(pattern, flags, &err, &erroff, &tables);
  SEXP out = PROTECT(allocVector(VECSXP, 3));
  SEXP nms = PROTECT(allocVector(STRSXP, 3));
  SET_STRING_ELT(nms, 0, mkChar("error"));
  SET_STRING_ELT(nms, 1, mkChar("capture_count"));
  SET_STRING_ELT(nms, 2, mkChar("names"));
  setAttrib(out, R_NamesSymbol, nms);
  if (!re) {
    char buf[256];
    pcre2_get_error_message(err, (PCRE2_UCHAR *) buf, sizeof buf);
    SET_VECTOR_ELT(out, 0, mkString(buf));
    free_tables(tables);
    UNPROTECT(2);
    return out;
  }
  uint32_t ncap = 0, namecount = 0, entry = 0;
  PCRE2_SPTR table = NULL;
  pcre2_pattern_info(re, PCRE2_INFO_CAPTURECOUNT, &ncap);
  pcre2_pattern_info(re, PCRE2_INFO_NAMECOUNT, &namecount);
  pcre2_pattern_info(re, PCRE2_INFO_NAMEENTRYSIZE, &entry);
  pcre2_pattern_info(re, PCRE2_INFO_NAMETABLE, &table);
  SET_VECTOR_ELT(out, 1, ScalarInteger((int) ncap));
  SEXP names = PROTECT(allocVector(STRSXP, (R_xlen_t) ncap));
  for (uint32_t i = 0; i < ncap; i++) SET_STRING_ELT(names, i, mkChar(""));
  for (uint32_t i = 0; i < namecount; i++) {
    PCRE2_SPTR e = table + (size_t) entry * i;
    int group = (e[0] << 8) | e[1];
    if (group >= 1 && (uint32_t) group <= ncap)
      SET_STRING_ELT(names, group - 1, mkCharCE((const char *) e + 2, (flags & F_UTF) ? CE_UTF8 : CE_NATIVE));
  }
  SET_VECTOR_ELT(out, 2, names);
  pcre2_code_free(re);
  free_tables(tables);
  UNPROTECT(3);
  return out;
}

SEXP oracle_pcre_version(void) {
  char buf[64];
  pcre2_config(PCRE2_CONFIG_VERSION, buf);
  int unicode = 0, jit = 0;
  pcre2_config(PCRE2_CONFIG_UNICODE, &unicode);
  pcre2_config(PCRE2_CONFIG_JIT, &jit);
  SEXP out = PROTECT(mkString(buf));
  setAttrib(out, install("unicode"), ScalarLogical(unicode));
  setAttrib(out, install("jit"), ScalarLogical(jit));
  UNPROTECT(1);
  return out;
}

/* The C library's towupper() or towlower() of each code point, in the
 * current locale, as R's \U and \L in gsub(perl = TRUE) use them (via
 * towctrans()). Where wchar_t has 16 bits (Windows), a code point past
 * the BMP is two surrogates, which no case mapping changes. */
SEXP oracle_wcase(SEXP cps, SEXP upper_) {
  int upper = asLogical(upper_);
  R_xlen_t n = XLENGTH(cps);
  SEXP out = PROTECT(allocVector(INTSXP, n));
  int *pi = INTEGER(cps), *po = INTEGER(out);
  for (R_xlen_t i = 0; i < n; i++) {
    int c = pi[i];
    if (c == NA_INTEGER || c < 0 || (sizeof(wchar_t) < 4 && c > 0xFFFF)) {
      po[i] = c;
      continue;
    }
    wint_t r = upper ? towupper((wint_t) c) : towlower((wint_t) c);
    po[i] = (int) r;
  }
  UNPROTECT(1);
  return out;
}
