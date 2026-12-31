# base-r-fuzz

Differential fuzzing of base R with
[zufuzz](https://github.com/pedrobtz/zufuzz). Each harness calls base R
on fuzzed inputs and compares the result with an oracle that knows the
answer. Confirmed differences are drafted as R bug reports in
pedrobtz/r-bugs. [PLAN.md](PLAN.md) has the design and the stages.

## Related work

[r-devel/r-oss-fuzz](https://github.com/r-devel/r-oss-fuzz) fuzzes base R
continuously on [OSS-Fuzz](https://github.com/google/oss-fuzz/tree/master/projects/r).
Its C harnesses are guided by coverage and look mainly for crashes, memory
errors and hangs in R trunk on Linux, under AddressSanitizer. Both projects
reach dates, number parsing and formatting, distributions, `iconv()`,
serialization and the byte code compiler, but ask different questions: there,
whether a call is safe on any input; here, whether its answer is right, and
the same on every platform.

So this repository puts its effort into oracles and the comparison of
platforms, and leaves the long search for crashes to OSS-Fuzz. The monthly
sanitised run adds UndefinedBehaviorSanitizer and this repository's own
inputs. Before reporting a crash or a hang, check whether r-oss-fuzz already
carries a fix in its `patches/`.

For packages rather than base R, see
[CBTF](https://github.com/mcol/caught-by-the-fuzz) and
[RcppDeepState](https://github.com/akhikolla/RcppDeepState).

## Layout

- `harnesses/<name>.R`: one target and its oracle. It defines
  `test_one_input(data)` and calls `zufuzz::fuzz()`.
- `harnesses/<name>.gen.R` (optional): `generate(n)` returns `n` inputs
  as raw vectors, and `describe(bytes)` says how the summary shows one.
  Without it, inputs are random 8-byte strings.
- `harnesses/lib/`: code shared by harnesses and generators, such as the
  exact decimal arithmetic of the number harnesses, the 32-bit
  arithmetic of the integer ones, the R value decoder and comparator
  of the serialization harnesses (`r_value.R`), the proleptic
  Gregorian calendar of the date harnesses (`civil.R`), the program
  generator and shrinker of the byte compiler harness (`bc_program.R`),
  and the case decoder of the ALTREP harness, which builds each vector
  through R's ALTREP classes and as an ordinary copy (`altrep_case.R`).
  `platform.R` gives every harness `platform_output()`, which hashes
  each output for the comparison of platforms (below). It is not a
  harness.
- `oracle/`: an R package whose C code calls the C runtime's `snprintf()`
  and `strtod()` (`oracle::c_snprintf()`, `oracle::c_strtod()`), so that
  a harness can check R against an independent implementation.
  `c_strtod()` gives `strtod()` at most 26 significant digits of a
  decimal and brackets longer ones exactly, as R patch group 1 does,
  because the `strtod()` of macOS aborts on some long strings
  (base-r-fuzz#20). It also
  has a strict UTF-8 decoder (`oracle::utf8_scan()`) and a UTF-8, UTF-16LE
  and UTF-32LE encoder (`oracle::utf_encode()`), written from the Unicode
  Standard. For the integer harnesses it calls `strtol()`
  (`oracle::c_strtol()`) and `snprintf()` with one `%d`, `%i`, `%o`,
  `%x` or `%X` conversion (`oracle::c_snprintf_int()`). For the
  `accumulators` harness it models R's `sum`, `prod`, `cumsum`, `mean`
  and `var` in C, with a long double or a double accumulator
  (`oracle::model_sum()` and its siblings). For Stage 11 it links
  MPFR and computes correctly rounded references for the special
  functions, the Bessel functions and the distributions
  (`oracle::mp_special()`, `mp_bessel()`, `mp_dist()`, `mp_qcheck()`,
  `mp_qdiscrete()`); `oracle/configure` finds MPFR with pkg-config or
  under the Homebrew and MacPorts prefixes, and Rtools has it on
  Windows.
  `oracle/tests/` checks the oracle itself, the UTF-8 code against
  published test vectors.
- `corpus/<name>/`: seeds, plus every input that ever found a bug.
- `findings/README.md`: the catalogue of every bug found, one row per
  bug with its Bugzilla status, and `findings/<id>.md`, a note per bug.
- `findings/known.tsv`: the fingerprints of bugs already reported.
- `scripts/run.R`: the runner.
- `scripts/compare.R`: the comparison of platforms, run after the
  matrix.

## Running a harness locally

```sh
Rscript -e 'install.packages("zufuzz", repos = c(
  "https://pedrobtz.r-universe.dev", "https://cloud.r-project.org"))'
R CMD INSTALL oracle
Rscript oracle/tests/oracle.R
Rscript oracle/tests/utf8.R
Rscript oracle/tests/integer.R
Rscript oracle/tests/mpfr.R
Rscript scripts/run.R double_roundtrip 60
```

The arguments are the harness name, the fuzzing budget in seconds
(default 60) and an optional seed (default: today's date as `YYYYMMDD`,
or `FUZZ_SEED`). The runner:

1. replays `corpus/<name>/`;
2. fuzzes for the whole budget, in batches, without stopping at a
   finding;
3. groups the findings by fingerprint, replays the first input of each,
   and marks each fingerprint known or new for this platform;
4. writes `run-output/<name>/summary.md`, `fingerprints.tsv`, and up to
   three artifacts (input and zufuzz sidecar) per fingerprint under
   `findings/<hash>/`, with the fingerprint in `FINGERPRINT`.

Before fuzzing, the runner also runs a fixed batch of 500 generated
inputs (`platform_inputs` in the generator changes the count) from the
seed `PLATFORM_SEED` (default 9). With the corpus, these are the inputs
every platform sees. For each, every `platform_output()` call adds a
row to `platform.tsv.gz`, and `platform-inputs.tsv.gz` keeps each input
with its fingerprints.

It exits 1 only on a new fingerprint, a corpus finding that is not
known, or a harness that does not run. Known bugs are counted but do not
fail the run. To reproduce one input, run
`zufuzz::replay("harnesses/<name>.R", "<artifact>")`.

## Fingerprints

A harness reports a finding with
`stop(errorCondition(message, class = "check_failure"))`. Each line of
the message is one fingerprint: the check, the side that broke where the
oracle can tell, and the input's class, never the value. For example:

```text
sprintf %.17g: parse: ordinary 1e23..1e307
```

A difference that R's help documents as platform-dependent is not a
bug: the harness drops it on that platform only, from a table that
cites the help text, as `utf8_iconv` does for iconv's validity checks.

The runner prefixes the harness name. zufuzz's own fingerprint is kept
in `fingerprints.tsv`, but it is not used: it leaves the message out, so
every check behind one `stop()` call would share it. Any other error is
fingerprinted by its class and the first line of its message.

## findings/known.tsv

One row per known fingerprint and platform, tab-separated. The platforms
are `linux-x86_64`, `macos-aarch64`, `windows-x86_64` and
`windows-aarch64`, from `Sys.info()` and `R.version$arch`.

| column | meaning |
| --- | --- |
| `fingerprint` | the full fingerprint, harness name included |
| `platform` | `<os>-<arch>`, such as `windows-aarch64`, or `*` for all |
| `issue` | the r-bugs issue, such as `pedrobtz/r-bugs#4` |
| `note` | what the bug is, in a few words |

When a run reports a new fingerprint, check its artifact. If it is a bug
already drafted, add a row here. If it is a new bug, draft it in
pedrobtz/r-bugs first, add its input to `corpus/<name>/`, and then add
the row. The summary also lists known fingerprints a run did not see,
which is how a fix in R-devel shows up.

## CI

`.github/workflows/fuzz.yml` runs every harness on Linux x86_64, macOS
arm64, Windows x86_64 and Windows arm64, each on R release and R-devel,
without failing fast. A push to a pull request runs one of those jobs,
Linux on R release, and the label `full-ci` runs them all. Pull requests
fuzz for 60 seconds per harness and a manual run for the budget it is given. The weekly run takes R-devel
only and draws no random inputs. Each job writes its table to the job
summary and uploads `run-output/` as the `findings-<os>-r-<version>`
artifact.

On pull requests and in the scheduled runs only the corpus and the fixed
batch gate (#42). `BRF_GATE=corpus,fixed` makes `scripts/run.R` report a
new fingerprint whose first input came from the random batches as
`**NEW** (not gating)` without failing, so a pull request fails only on
what its change can have caused, and a scheduled run on what a change in
R or the platform can have. Manual runs leave `BRF_GATE` unset and fail
on every new fingerprint. `sanitised.yml` sets it the same way.

When the whole matrix ran, the `compare platforms` job then reads every artifact and compares the
jobs of one R version, input by input, by the hashes of each output. CI
sets `PLATFORM_SEED` to 9, so every job and every run draws the same
fixed batch; on manual runs it is the run id, so each draws a new one. A
difference is explained, and left out, when the platforms that no check
flagged and no harness accepted as documented agree, or differ the same
way as the oracle's reference, or when only `NA` against `NaN` differs
(`?NA`). Any other difference gets a fingerprint:

```text
platforms: deparse_roundtrip: deparse exact: double: differs on windows-aarch64
```

It names the platforms whose value is not the reference group's: that
of Linux x86_64, else macOS arm64, else Windows x86_64. When the
oracle's reference is one value everywhere, the tail is instead `not
the oracle's value on <platforms>`. `differences.tsv` has the full
partition and the values.
Its rows in `findings/known.tsv` use the platform `*`, `r-release` or
`r-devel`. The job writes `summary.md` and `differences.tsv` to the
`compare-platforms` artifact, and fails only on a new fingerprint.

### When each runs

Repeating a run finds more only by drawing more random inputs, and then
the total time counts, not how often. A schedule is for noticing that
something changed under the same inputs, so the two are kept apart:

| purpose | when | how |
| --- | --- | --- |
| a change in R-devel, or a fix | weekly | `fuzz.yml`: R-devel, the corpus and the fixed batch |
| memory errors and undefined behaviour | monthly | `sanitised.yml` |
| a new R release | when it comes out | `gh workflow run fuzz.yml -f r=release` |
| a change to a harness | each push to a pull request | `fuzz.yml`: one Ubuntu job on R release |
| the same on every platform, and under the sanitizers | before merging what can differ there | the label `full-ci` on the pull request |
| new bugs | when there is time to triage them | `gh workflow run fuzz.yml -f budget=500` |

## Findings log

Artifacts expire after 90 days, so the last job of every scheduled and
manual run, `record findings`, adds the run to the
[`findings-log`](https://github.com/pedrobtz/base-r-fuzz/tree/findings-log)
branch (`scripts/record.R`). Its README lists the fingerprints to triage,
one row per input. The branch keeps:

- `findings.tsv`: each new fingerprint and platform, when it was first and
  last seen, in how many runs, and its first input;
- `inputs/`: those inputs, named for the harness, ready to copy to
  `corpus/<harness>/`, with the sanitizer's report where there is one;
- `runs.tsv`: every harness run, with its verdict, R version and
  executions. A harness with no result did not run or was cut off.

A finding leaves the list once `findings/known.tsv` has its row and the
next run is recorded; delete the rows of a harness mistake once it is
fixed. Pull requests are not recorded. To add a run by
hand, download its artifacts with `gh run download <id> -D artifacts` and
run `RUN_ID=<id> RUN_DATE=<date> WORKFLOW=<fuzz|sanitised> Rscript
scripts/record.R artifacts <checkout of findings-log>`.

## Sanitised R

`.github/workflows/sanitised.yml` (Stage 10) runs every harness on
R-devel built with AddressSanitizer and UndefinedBehaviorSanitizer, on
Linux x86_64, so memory errors and undefined behaviour are findings too.
One job builds R from trunk (`scripts/sanitised-r.sh`), keeps the build
per svn revision in the Actions cache, and installs zufuzz. Then one job
per harness, at most seven at a time, fuzzes it: 300 seconds on pull
requests and 1800 in the monthly run. A pull request runs it only with
the label `full-ci`. Each job writes its table to the
job summary and uploads `run-output/` as `findings-sanitised-<harness>`.

R is built here because no image instruments it with both sanitizers:
`rocker/r-devel-san` has built R with UBSan only since 2018, and r-hub's
ASan images link the sanitizer runtimes into an R whose own code is not
instrumented. The configuration is CRAN's gcc-ASAN one, with gcc 14,
`float-cast-overflow` added and ASan made recoverable
(`scripts/sanitised-r.sh` gives the reasons).

With `BRF_SANITIZER` set, `scripts/run.R` gives each harness's child
`halt_on_error=0` for both sanitizers, so a report leaves the batch
running. The harness frames each input on stderr
(`harnesses/lib/platform.R`), and `scripts/sanitizer.R` attributes every
report to the input whose frame holds it. An input whose frame never
closes ended the process: it is recorded with its report, and the
inputs that never started run again in a fresh process. A report becomes
the fingerprint

```text
date_civil: sanitizer: UBSan: float-cast-overflow: src/main/datetime.c:do_D2POSIXlt
```

that is, the harness, the sanitizer, ASan's bug type or UBSan's check,
and the top frame in R's sources, with the file relative to the source
tree. It never holds an address, a line or a value. A report whose top
frame is in a package says `package <pkg>: <file>:<function>`. An input
that ends the process with no report gives `died: exit status <n>, no
sanitizer report`. Reports from starting R or loading packages belong to
no input. UBSan reports each source location once per process, so a
count is the number of batches in which an input showed it first.

`findings/sanitizer-exclusions.tsv` lists the reports that are not R
bugs, each with its reason and citation, by the fingerprint without the
harness name. They are counted and never fail a run. Known sanitizer
findings are rows of `findings/known.tsv` for `linux-x86_64`, as for any
other finding. Ordinary runs ignore those rows.

## Maths and distributions

`special_functions`, `bessel` and `distributions` (Stage 11) check
`gamma`, `lgamma`, `beta`, `lbeta`, `log1p`, `expm1`, the six Bessel
functions and `d`, `p` and `q` of 18 distributions, in both tails and
on both scales, against MPFR, with `q(p(x))` round trips. The shared
code is `harnesses/lib/maths.R`. The error is mixed forward-backward
(Higham 2002, section 1.5): a value is right when it is within the
tolerance, in ulps, of the exact value at some inputs within an ulp of
the given ones. Each harness's header gives its tolerances and the
documentation or measurement that justifies each, and the exclusions
R documents. A quantile is judged by the backward error of its tail.
Every R call has 10 seconds (`setTimeLimit()`) and every oracle call 2
seconds of CPU, so a hang is the finding `slow` rather than a stuck
job.

A fingerprint names the function without its tail or scale, how it
failed, and a class of the inputs, never a value:

```text
distributions: qhyper: below the quantile: far tail
```

For the platform comparison, a value within its tolerance that is not
bit for bit the oracle's is marked documented, since C libraries
differ in the last bits.

MPFR has no tails or fractional-order Bessel functions, so
`oracle/src/mpfr.c` builds them itself. `scripts/audit/` checks that code
against Arb, which has its own formulas and proven error bounds. On
2026-12-31, over 30,522 references from the corpus and generated inputs,
30,281 were the same double, 3 differed in the last bit (`pexp()`, at an
exact tie; the tolerance is 16) and 238 were undecided, 196 of them
boundary values of 0, 1 or infinity. Run it after changing the oracle; CI
does not.

MPFR comes from `apt-get install libmpfr-dev` on Linux, `brew install
mpfr` on macOS and Rtools on Windows; `fuzz.yml` and `sanitised.yml`
install it.

## Exact tests

`exact_tests` checks the Wilcoxon and signed rank distributions and the
exact p-values of `cor.test()` (Kendall and Spearman), `ansari.test()`,
`ks.test()` and `fisher.test()`. Its oracle is counting, in plain R
(`harnesses/lib/exact_counts.R`): the sizes are kept where every count is
a whole number below 2^53, so a reference is one count over another,
correctly rounded. `Rscript harnesses/lib/test_exact_counts.R` checks the
counts against brute force on small cases.

## Stage 3 R bugs

`serialize_roundtrip` and `deparse_roundtrip` found these on R 4.6.2, on
every platform. Their fingerprints are in `findings/known.tsv`.

- pedrobtz/r-bugs#14: complex numbers deparse to text that reads back
  as another value (an `NA` part loses the other part's digits, complex
  constants in calls, `NA_complex_` next to other numbers).
- pedrobtz/r-bugs#15: names and strings deparse unescaped, or with
  escapes the parser refuses.
- pedrobtz/r-bugs#16: `=` calls, named raw vectors, pairlists with empty
  elements and `->` do not round trip.
- pedrobtz/r-bugs#17: `identical()` fails with "protection stack
  overflow" on two environments that hold themselves in an attribute.
- pedrobtz/r-bugs#18: putting such an environment into a list overflows
  the C stack and kills R. The generator avoids these environments.
