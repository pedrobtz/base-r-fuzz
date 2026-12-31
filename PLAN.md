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
  without compiled code. It also models R's accumulators with a long
  double or a double sum.
- `corpus/<name>/`: seeds, plus every input that ever found a bug. The
  inputs are replayed on every run.
- `findings/`: the record of every bug found. `findings/README.md` is
  the catalogue, one row per bug: id, stage, harness, platforms, R
  versions, a one-line summary, its r-bugs draft, its Bugzilla status
  (not checked, duplicate of PR#n, filed as PR#n, fixed in rNNNNN) and
  its `known.tsv` fingerprints. `findings/<id>.md` holds the minimal
  reproduction, the cause where known, and the evidence (run links).
  `findings/known.tsv` is what the runner reads.

### Recording findings

Every stage records its findings in the repo in the same pull request
that adds the harness: a catalogue row and a `findings/<id>.md` per
bug, plus the `known.tsv` rows. Harness mistakes and documented
behaviour are recorded too, in the harness header, so they are not
rediscovered. A finding is never recorded only in a pull request, an
issue or a chat. When a draft is filed upstream or fixed, the catalogue
row is updated.

## CI

- Scheduled to notice changes in R (`fuzz.yml` weekly on R-devel, without
  random inputs; `sanitised.yml` monthly), and dispatchable to search for
  new bugs or to check an R release (README, "When each runs").
- The matrix: Linux x86_64, macOS arm64, Windows x86_64 and Windows arm64
  (`windows-11-arm`), on R release and R-devel. A push to a pull request
  runs Linux on R release only; the label `full-ci` runs all of it.
- zufuzz is installed from pedrobtz.r-universe.dev.
- Each harness first replays its corpus, which must pass. It then fuzzes
  for a fixed budget, and uploads any finding as an artifact.
- A manual run fails only on a new finding or a corpus regression.
- On pull requests and in the scheduled runs only what a change can have
  caused gates (#42).
  The fixed-seed batch uses one stable seed (`PLATFORM_SEED` 9), so it
  is the same batch on every such run. A new fingerprint from the
  corpus or that batch fails the run; one from the random batches is
  reported in the summary, marked not gating (`BRF_GATE=corpus,fixed`).
  Manual runs draw a new fixed batch each run and gate on every origin.
- The matrix does not fail fast: every platform runs to the end.
- After the matrix, a comparison job puts the platforms side by side.
  Every harness hashes each output over inputs that are the same on
  every platform: the corpus and a fixed-seed batch. The job fails on
  an output that differs between platforms when no check, oracle or
  documented exclusion explains the difference.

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

## Paused on 27 December 2026

Bug finding is paused at Stage 12. Stages 1 to 11 are merged. Stage 12's
work in progress is on the branch `stage-12-regex` (head `8070a7a`), with no
pull request.

- **Done on the branch:** the PCRE2 oracle (`oracle/src/pcre.c`, interpreter
  and a DFA mode as the TRE reference), `harnesses/lib/regex.R`, and the
  `regex_perl` harness. The scratch driver and probes are in
  `wip-stage-12/`; they do not belong in the final pull request.
- **Not done:** the `regex_tre` and `regex_fixed` harnesses and the
  `useBytes` checks; the oracle's self-test and `SystemRequirements`; PCRE2
  installs in `fuzz.yml` and `sanitised.yml`; documentation; CI runs.
- **Candidates seen, macOS arm64 only, Bugzilla not searched:** a stack
  buffer overflow in `\U`/`\L` replacements (`R_pcre_string_adj`);
  `gregexpr(perl = TRUE)` restarting inside a UTF-8 character;
  `regmatches<-` turning `NA` into `"NA"`; TRE `gregexpr` missing the empty
  match in `""`; TRE `strsplit` and characters outside the BMP; TRE
  following one empty path only (`tre_match_empty`); TRE negated brackets
  with overlapping items; and `?sub`'s wording on `\U`.
- **To triage:** what the scheduled runs find while paused is on the
  `findings-log` branch (README, "Findings log").
- **To resume:** write `regex_tre.R` from `regex_perl.R`, confirm with
  `Rscript wip-stage-12/try.R ere tre 20000 11` that no plain "differs"
  fingerprint remains, finish the list above, dispatch `fuzz.yml` on the
  branch, search Bugzilla, then get r-findings issue numbers before the
  notes, rows and seeds.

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

### Second round

Stages 0 and 7 to 14 run one at a time, in this order. Each records
its findings as above before the next starts.

- **Stage 0: Catalogue and triage.** Write `findings/README.md` and one note
  per bug for everything found so far (r-bugs#4 to #30). Check each
  against R's Bugzilla and R-devel's NEWS for duplicates and fixes,
  and record the result in its row.
- **Stage 7: Byte compiler.** Generated expressions run interpreted and through
  `compiler::cmpfun()` must give `identical()` results, warnings and
  errors. r-bugs#29 (`-0` folded to `0`) was found by accident.
- **Stage 8: ALTREP.** Compact sequences (`1:n`, `seq_len()`), deferred string
  conversions and wrapped vectors must give the same results as their
  materialised copies through `sum`, `mean`, `range`, `sort`, `order`,
  `rev`, `[`, `[<-`, `is.na`, `anyNA`, `match`, `unique` and
  `duplicated`.
- **Stage 9: Platforms agree.** Each harness also writes a hash of every
  output. A comparison job after the matrix fails on an input whose
  output differs between platforms and that no oracle explains. Adds
  harnesses for `sum`, `mean`, `cumsum`, `prod`, `var` and
  `round`/`signif`, where long double is the suspected cause.
- **Stage 10: Sanitised R.** The existing harnesses run on R-devel built with
  ASan and UBSan, so memory errors and undefined behaviour are findings
  too. R is built here with CRAN's gcc-ASAN settings
  (`scripts/sanitised-r.sh`): `rocker/r-devel-san` has been UBSan-only
  since 2018, and r-hub's sanitizer images do not instrument R itself.
- **Stage 11: Maths and distributions.** `gamma`, `lgamma`, `beta`, `lbeta`,
  `log1p`, `expm1`, the Bessel functions, and `d`/`p`/`q` of the main
  distributions, against MPFR in `oracle` (ulp error with a recorded
  tolerance), plus `q(p(x))` round trips. The error is mixed
  forward-backward, so an ill-conditioned input is not blamed on R;
  each tolerance cites R's documented accuracy or the algorithm's own
  target, and three harnesses (`special_functions`, `bessel`,
  `distributions`) share `harnesses/lib/maths.R`.
- **Stage 12: Regular expressions.** `perl = TRUE` against PCRE2 called
  directly, TRE against PCRE2 on the syntax both accept, `fixed =
  TRUE` against a plain search, and `useBytes` consistency, through
  `grepl`, `regexpr`, `gregexpr`, `regexec`, `sub`, `gsub`,
  `strsplit` and `regmatches<-`.
- **Stage 13: Input and output.** Round trips through `memCompress` and
  `memDecompress` (against zlib, bzip2 and xz), `gzcon`,
  `readBin`/`writeBin` (sizes and endianness), `writeLines`/
  `readLines` with encodings, and `write.table`/`read.table`.
- **Stage 14: Sorting and matching.** `order` and `sort` (radix against shell,
  ties, `NA`, `decreasing`, `method`), `rank`, `unique`, `duplicated`
  and `match`, against a reference model and each other.

Later, and not planned yet: an R build instrumented for coverage, with
the zufuzz.libfuzzer companion, so guidance reaches base R's C code.
