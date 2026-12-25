# Plan

Differential fuzzing of base R with
[zufuzz](https://github.com/pedrobtz/zufuzz). Each harness calls base R
functions on fuzzed inputs and compares the result with an oracle that
knows the answer. A confirmed difference is drafted as an R bug report in
pedrobtz/r-bugs, then filed on R's Bugzilla by the maintainer.

zufuzz's coverage guidance sees only R closures. Most of base R is a
thin layer over C, so the harnesses rely on their oracles, not on
guidance. Guidance from R's own C code would need an instrumented R build
and the zufuzz.libfuzzer companion. That is out of scope here.

## Layout

- `harnesses/<name>.R`: one target and its oracle per file.
- `oracle/`: a small R package whose compiled code calls the C runtime
  (`snprintf`, `strtod`, a UTF-8 decoder). Base R has no access to these
  without compiled code.
- `corpus/<name>/`: seeds, plus every input that ever found a bug. The
  inputs are replayed on every run.
- `findings/`: the sidecars and minimised inputs, with a note per bug and
  a link to its r-bugs draft.

## CI

- Scheduled nightly and dispatchable.
- The matrix: Linux x86_64, macOS arm64, Windows x86_64 and Windows arm64
  (`windows-11-arm`), on R release and R-devel.
- zufuzz is installed from pedrobtz.r-universe.dev.
- Each harness first replays its corpus, which must pass. It then fuzzes
  for a fixed budget, and uploads any finding as an artifact.
- A run fails only on a new finding or a corpus regression.
- The matrix does not fail fast: every platform runs to the end.

## Findings

A run never stops at the first finding. It spends its whole budget and
keeps every failing input, so one run can turn up several bugs.

- **Every check on every input.** A harness runs all its checks before it
  reports, and its error names every check that failed.
- **Fingerprints that separate bugs.** The error message names the check,
  the side that broke where the oracle can tell (format or parse), and the
  input's class (for doubles: subnormal, near `DBL_MAX`, ordinary, by
  decade). It never contains the value itself, which is in the artifact.
  One bug then gives a handful of fingerprints, and a second bug among the
  first one's failures gets its own.
- **Known bugs.** `findings/known.tsv` lists the fingerprints of reported
  bugs, per platform, with the r-bugs issue each belongs to. A finding
  that matches one is counted in the summary but does not fail the run.
  Only a new fingerprint turns the run red.
- **Summary.** Each run writes one table per platform to the job summary:
  every fingerprint, its count, its first input, and known or new.

## Stages

Stage 1 comes first. Stages 2 to 5 are independent and can run in
parallel once it is merged.

1. **Skeleton.** Layout, runner script, the `oracle` package and the CI
   matrix, with one trivial harness that runs end to end. The runner
   keeps going after findings, groups them by fingerprint, and reads
   `findings/known.tsv`, as above.
2. **Numbers.** Three checks:
   - `sprintf("%.17g")` and `format(digits = 17)` against the C
     runtime's `snprintf`;
   - `as.numeric()` and the parser against `strtod`;
   - the round trip from double to text to double, which must return
     the same bits;
   - `formatC()` and `dput()`/`deparse()` of doubles, which go through
     the same formatting code.

   The corpus starts with r-bugs#4's inputs, so Windows arm64 must
   report it.
3. **Serialization and deparsing.** `serialize()`/`unserialize()` over
   every version, and `deparse()`/`parse()`, over values from zufuzz's
   R object generator. Each must round trip to an `identical()` value.
4. **Text encoding.** `utf8ToInt()`, `intToUtf8()`, `validUTF8()`,
   `iconv()` and `enc2utf8()` against a reference UTF-8 decoder in
   `oracle`, over arbitrary bytes.
5. **Integers and formatting.** `strtoi()`, `as.integer()` on strings,
   `format()` and `formatC()` against the C runtime, and `bitwAnd()` and
   its siblings against plain arithmetic.

6. **Dates and times.** `as.POSIXct()`/`format()` and `as.Date()`
   round trips, and `difftime()` against plain arithmetic.

Later, and not planned yet: regular expressions against PCRE2 and TRE
directly.
