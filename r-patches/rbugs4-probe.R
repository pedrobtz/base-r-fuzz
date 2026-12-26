# Probes for r-bugs#4 (decimal conversions where long double is double,
# and trio's sprintf on Windows).  Run as
#   Rscript rbugs4-probe.R <outdir> <label>
# Writes <outdir>/probes-<label>.tsv (probe, value) and
# <outdir>/g17-<label>.txt (the %.17g strings of 100,000 random doubles,
# one per line), so that a later job can compare the strings with glibc's.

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
  '[info] sprintf("%a", .Machine$double.xmax)' =
    sprintf("%a", .Machine$double.xmax),
  'sprintf("%5.1f|%-8.3e|%+g", pi, pi, pi)' =
    sprintf("%5.1f|%-8.3e|%+g", pi, pi, pi),
  'sprintf("%f %e", Inf, NaN)' = sprintf("%f %e", Inf, NaN),
  'round-trip failures (of 100000 %.17g)' =
    as.character(sum(back != x | is.na(back)))
)

writeLines(paste(names(probes), probes, sep = "\t"),
           file.path(outdir, sprintf("probes-%s.tsv", label)))
writeLines(g17, file.path(outdir, sprintf("g17-%s.txt", label)))
writeLines(paste(names(probes), probes, sep = " = "))
