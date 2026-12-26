# Probes for r-bugs#4 (decimal conversions where long double is double,
# and trio's sprintf on Windows) and r-bugs#24 (trio's integer flags).
# Run as
#   Rscript rbugs4-probe.R <outdir> <label>
# Writes <outdir>/probes-<label>.tsv (probe, value),
# <outdir>/g17-<label>.txt (the %.17g strings of 100,000 random doubles,
# one per line) and <outdir>/ha-<label>.txt (the %a strings of those
# that are normal and of both ends of every binade), so that a later job
# can compare the strings with glibc's.  Rows marked [info] are shown but
# not gated; [time] rows are seconds, the median of three runs.

args <- commandArgs(trailingOnly = TRUE)
outdir <- if (length(args) >= 1) args[[1]] else "."
label <- if (length(args) >= 2) args[[2]] else "local"
dir.create(outdir, showWarnings = FALSE, recursive = TRUE)

## The bytes of a double, most significant first: exact everywhere, and
## independent of sprintf("%a"), which trio also implements.
hex <- function(x)
  paste0("0x", paste(rev(as.character(writeBin(x, raw(), endian = "little"))),
                     collapse = ""))

## The same 100,000 finite doubles on every platform: random bit
## patterns (R's RNG and readBin are platform independent).
set.seed(20261225)
bytes <- as.raw(sample.int(256L, 8L * 110000L, replace = TRUE) - 1L)
x <- readBin(bytes, "double", n = 110000L, size = 8L, endian = "little")
x <- x[is.finite(x)][1:100000]
g17 <- sprintf("%.17g", x)
back <- as.numeric(g17)

probes <- c(
  'R.version.string' = R.version.string,
  'svn rev' = R.version[["svn rev"]],
  'sizeof.longdouble' = as.character(.Machine$sizeof.longdouble),
  'sprintf("%.17g", 0.1)' = sprintf("%.17g", 0.1),
  'sprintf("%.0f", 2^53 - 1)' = sprintf("%.0f", 2^53 - 1),
  'sprintf("%.20e", 0.1)' = sprintf("%.20e", 0.1),
  'sprintf("%.0f", 2.5)' = sprintf("%.0f", 2.5),
  'sprintf("%.0f", 1e23)' = sprintf("%.0f", 1e23),
  'format(0.1, digits = 17)' = format(0.1, digits = 17),
  'dput(.Machine$double.xmax)' =
    paste(capture.output(dput(.Machine$double.xmax)), collapse = ""),
  'as.numeric("1.7976931348623157e+308")' =
    hex(as.numeric("1.7976931348623157e+308")),
  'as.numeric("0.9999999999999999")' = hex(as.numeric("0.9999999999999999")),
  'as.numeric("1.8000000000000003")' = hex(as.numeric("1.8000000000000003")),
  'sprintf("%a", 0.1)' = sprintf("%a", 0.1),
  'sprintf("%a", .Machine$double.xmax)' =
    sprintf("%a", .Machine$double.xmax),
  'sprintf("%a", 16 - 2^-49)' = sprintf("%a", 16 - 2^-49),
  'sprintf("%a", 2^-1008)' = sprintf("%a", 2^-1008),
  'sprintf("%a", 2^999)' = sprintf("%a", 2^999),
  'sprintf("%5.1f|%-8.3e|%+g", pi, pi, pi)' =
    sprintf("%5.1f|%-8.3e|%+g", pi, pi, pi),
  'sprintf("% g|%#.0f|%08.2f|%G|%#g", ...)' =
    sprintf("% g|%#.0f|%08.2f|%G|%#g", pi, 1, -1, 1e-5, 1),
  'sprintf("%.0f", c(0.5, 1.5, 2.5, 0.125 * 2^-50))' =
    paste(sprintf("%.0f", c(0.5, 1.5, 2.5, 0.125 * 2^-50)), collapse = " "),
  'sprintf("%.2f", c(0.125, 0.375))' =
    paste(sprintf("%.2f", c(0.125, 0.375)), collapse = " "),
  'sprintf("%.0f", 2^1023)' = sprintf("%.0f", 2^1023),
  'sprintf("%.1074f", 2^-1074), digits' =
    sub("^0[.]0*", "", sprintf("%.1074f", 2^-1074)),
  'sprintf("%f %e", Inf, NaN)' = sprintf("%f %e", Inf, NaN),
  'sprintf("% x|% o|%- 5x|% 05x", 255L, ...)' =
    sprintf("% x|% o|%- 5x|% 05x", 255L, 255L, 255L, 255L),
  'sprintf("%-#.3o|%-#.2o|%#.3o", 1L, 1L, 1L)' =
    sprintf("%-#.3o|%-#.2o|%#.3o", 1L, 1L, 1L),
  '[info] sprintf("%.5a", 0x1.fffffffffffffp+234)' =
    sprintf("%.5a", 0x1.fffffffffffffp+234),
  '[info] sprintf("%.1a", 0x1.28p+0)' = sprintf("%.1a", 0x1.28p+0),
  'round-trip failures (of 100000 %.17g)' =
    as.character(sum(back != x | is.na(back)))
)

## Speed of the conversions the patch changes, on the same doubles
## everywhere (set.seed); median of three runs, in seconds.
set.seed(1)
u <- runif(1e6)
v <- u * 10^sample(-300:300, 1e6, replace = TRUE)
timed <- function(f) {
  t <- function() system.time(f())[["elapsed"]]
  format(median(c(t(), t(), t())), nsmall = 3)
}
probes <- c(probes,
  '[time] sprintf("%.17g", runif(1e6))' = timed(function() sprintf("%.17g", u)),
  '[time] sprintf("%.15g", runif(1e6))' = timed(function() sprintf("%.15g", u)),
  '[time] sprintf("%.17g", runif(1e6) * 10^(-300:300))' =
    timed(function() sprintf("%.17g", v)),
  '[time] nchar(as.character(runif(1e6)))' =
    timed(function() nchar(as.character(u))),
  '[time] format(runif(1e6), digits = 15)' =
    timed(function() format(u, digits = 15)),
  '[time] sprintf("%a", runif(1e6))' = timed(function() sprintf("%a", u))
)

## %a of the normal doubles among x, and of both ends of every binade
k <- -1022:1023
ends <- c(2^k, 2^k * (2 - 2^-52), 2^k * (1 + 2^-52))
normal <- c(x[abs(x) >= .Machine$double.xmin], ends, -ends)
writeLines(sprintf("%a", normal), file.path(outdir, sprintf("ha-%s.txt", label)))

writeLines(paste(names(probes), probes, sep = "\t"),
           file.path(outdir, sprintf("probes-%s.tsv", label)))
writeLines(g17, file.path(outdir, sprintf("g17-%s.txt", label)))
writeLines(paste(names(probes), probes, sep = " = "))
