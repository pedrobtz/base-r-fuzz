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

## Stages

1. **Skeleton.** Layout, runner script, the `oracle` package and the CI
   matrix, with one trivial harness that runs end to end.
2. **Numbers.** Three checks:
   - `sprintf("%.17g")` and `format(digits = 17)` against the C
     runtime's `snprintf`;
   - `as.numeric()` and the parser against `strtod`;
   - the round trip from double to text to double, which must return
     the same bits.

   The corpus starts with r-bugs#4's inputs, so Windows arm64 must
   report it.
3. **Serialization and deparsing.** `serialize()`/`unserialize()` over
   every version, and `deparse()`/`parse()`, over values from zufuzz's
   R object generator. Each must round trip to an `identical()` value.
4. **Text encoding.** `utf8ToInt()`, `intToUtf8()`, `validUTF8()`,
   `iconv()` and `enc2utf8()` against a reference UTF-8 decoder in
   `oracle`, over arbitrary bytes.
5. **Integers and formatting.** `strtoi()`, `as.integer()` on strings,
   `format()` and `formatC()` against the C runtime.

Later, and not planned yet: regular expressions against PCRE2 directly,
and dates and times against a reference.
