# Exact decimal arithmetic on digit vectors, for the number harnesses.
#
# Sourced by harnesses and generators: harnesses/*.R are the harnesses,
# so shared code lives one level down and is never run as one.
#
# A decimal is list(d, e): d the significant digits, most significant
# first, with no leading or trailing zeros, and e the decimal exponent of
# the first digit, so the value is d[1].d[2]d[3]... x 10^e. Zero has no
# digits. Only magnitudes are handled; signs are the caller's business.

dec <- function(d, e) {
  d <- as.integer(d)
  nz <- which(d != 0L)
  if (!length(nz)) {
    return(list(d = integer(), e = 0L))
  }
  first <- nz[[1L]]
  last <- nz[[length(nz)]]
  list(d = d[first:last], e = as.integer(e - (first - 1L)))
}

# The decimal a string denotes: optional sign, digits with an optional
# point, an optional e/E exponent. Padding and flags are ignored.
# NULL when it is not a decimal number.
dec_parse <- function(s) {
  s <- sub("^[ ]*[+-]?[ ]*", "", sub("[ ]+$", "", s))
  m <- regmatches(s, regexec("^([0-9]*)\\.?([0-9]*)(?:[eE]([+-]?[0-9]+))?$", s, perl = TRUE))[[1L]]
  if (!length(m) || !nzchar(paste0(m[[2L]], m[[3L]]))) {
    return(NULL)
  }
  int <- m[[2L]]
  digits <- as.integer(strsplit(paste0(int, m[[3L]]), "")[[1L]])
  ex <- if (nzchar(m[[4L]])) as.integer(m[[4L]]) else 0L
  dec(digits, nchar(int) - 1L + ex)
}

# The exact decimal value of a finite double. C's printf gives every digit
# on glibc, macOS and the UCRT; 767 significant digits suffice for any
# double, and the oracle self-test checks the exactness.
dec_exact <- function(x) {
  dec_parse(oracle::c_snprintf("%.770e", abs(x)))
}

# The last digit's exponent.
dec_low <- function(a) a$e - length(a$d) + 1L

# a and b as digit vectors over the same positions, from hi down to lo.
dec_align <- function(a, b) {
  hi <- max(if (length(a$d)) a$e else -Inf, if (length(b$d)) b$e else -Inf)
  lo <- min(if (length(a$d)) dec_low(a) else Inf, if (length(b$d)) dec_low(b) else Inf)
  spread <- function(x) {
    v <- integer(hi - lo + 1L)
    if (length(x$d)) v[(hi - x$e + 1L):(hi - dec_low(x) + 1L)] <- x$d
    v
  }
  list(a = spread(a), b = spread(b), hi = hi)
}

dec_cmp <- function(a, b) {
  if (!length(a$d) || !length(b$d)) {
    return(sign(length(a$d)) - sign(length(b$d)))
  }
  if (a$e != b$e) {
    return(if (a$e > b$e) 1L else -1L)
  }
  v <- dec_align(a, b)
  diff <- which(v$a != v$b)
  if (!length(diff)) 0L else if (v$a[[diff[[1L]]]] > v$b[[diff[[1L]]]]) 1L else -1L
}

dec_add <- function(a, b) {
  if (!length(a$d)) return(b)
  if (!length(b$d)) return(a)
  v <- dec_align(a, b)
  s <- c(0L, v$a + v$b)
  while (any(s > 9L)) {
    carry <- s %/% 10L
    s <- s %% 10L + c(carry[-1L], 0L)
  }
  dec(s, v$hi + 1L)
}

dec_half <- function(a) {
  if (!length(a$d)) return(a)
  # Long division by 2: each digit halves, and an odd digit carries 5
  # into the next place. The appended 0 takes the last carry.
  d <- c(a$d, 0L)
  dec(d %/% 2L + c(0L, 5L * (d[-length(d)] %% 2L)), a$e)
}

dec_mid <- function(a, b) dec_half(dec_add(a, b))

# Adjacent doubles, by stepping the bits. x is finite and not negative.
bits_step <- function(x, by) {
  b <- as.integer(writeBin(x, raw(), size = 8L, endian = "little"))
  i <- 1L
  repeat {
    b[[i]] <- b[[i]] + by
    if (b[[i]] > 255L) {
      b[[i]] <- 0L
      i <- i + 1L
    } else if (b[[i]] < 0L) {
      b[[i]] <- 255L
      i <- i + 1L
    } else {
      break
    }
  }
  readBin(as.raw(b), "double", size = 8L, endian = "little")
}
next_up <- function(x) bits_step(x, 1L)
next_down <- function(x) bits_step(x, -1L)
mantissa_even <- function(x) {
  (as.integer(writeBin(x, raw(), size = 8L, endian = "little")[[1L]]) %% 2L) == 0L
}

# 2^1024, the first value past DBL_MAX, as if the exponent went on.
dec_2_1024 <- local({
  cache <- NULL
  function() {
    if (is.null(cache)) {
      h <- dec_exact(2^1023)
      cache <<- dec_add(h, h)
    }
    cache
  }
})

# Whether y is the correctly rounded double (ties to even) of the
# decimal s, both magnitudes: y is 0, a finite positive double or Inf.
dec_rounds_to <- function(s, y) {
  if (is.infinite(y)) {
    top <- .Machine$double.xmax
    return(dec_cmp(s, dec_mid(dec_exact(top), dec_2_1024())) >= 0L)
  }
  up <- if (y == .Machine$double.xmax) dec_2_1024() else dec_exact(next_up(y))
  ey <- dec_exact(y)
  hi <- dec_mid(ey, up)
  lo <- if (y == 0) NULL else dec_mid(dec_exact(next_down(y)), ey)
  even <- mantissa_even(y)
  c_hi <- dec_cmp(s, hi)
  if (c_hi > 0L || (c_hi == 0L && !even)) {
    return(FALSE)
  }
  if (is.null(lo)) {
    return(TRUE)
  }
  c_lo <- dec_cmp(s, lo)
  c_lo > 0L || (c_lo == 0L && even)
}

# The decimal as a string of significant digits and an exponent.
dec_format <- function(a, exponent = TRUE) {
  if (!length(a$d)) return("0")
  digits <- paste(a$d, collapse = "")
  mant <- if (nchar(digits) > 1L) paste0(substr(digits, 1L, 1L), ".", substring(digits, 2L)) else digits
  if (exponent) paste0(mant, "e", a$e) else mant
}
