# Inputs for posixct_zones: 8 bytes, a little-endian double; 1 byte,
# the zone; 1 byte, the mode (even: an instant; odd: a local time).
#
# Uniform times almost never fall near a transition, so most inputs are
# within a few hours of one: the transitions of each zone between 1850
# and 2150, found here from R's own offsets (the harness checks R's
# consistency, not the offsets). Local-time inputs near a transition
# fall in the gap or the overlap about half the time. The rest are
# uniform over 1750..2190 and the day Pacific/Apia skipped.
zones <- c("America/New_York", "Europe/London", "Australia/Lord_Howe", "Pacific/Apia")

transitions <- local({
  cache <- list()
  function(i) {
    if (is.null(cache[[as.character(i)]])) {
      zone <- zones[[i]]
      off <- function(u) unclass(as.POSIXlt(.POSIXct(u, tz = zone)))$gmtoff
      grid <- seq(-3.8e9, 5.7e9, by = 6 * 3600)
      o <- off(grid)
      at <- which(diff(o) != 0 & !is.na(diff(o)))
      lo <- grid[at]
      hi <- grid[at + 1L]
      before <- o[at]
      # Bisect every step to the second: off(lo) is before, off(hi) not.
      while (any(hi - lo > 1)) {
        mid <- floor((lo + hi) / 2)
        same <- off(mid) == before
        lo <- ifelse(same, mid, lo)
        hi <- ifelse(same, hi, mid)
      }
      cache[[as.character(i)]] <<- data.frame(at = hi, before = before, after = o[at + 1L])
    }
    cache[[as.character(i)]]
  }
})

encode_z <- function(t, zone, local) {
  c(writeBin(t, raw(), size = 8L, endian = "little"), as.raw(zone - 1L), as.raw(if (local) 1L else 0L))
}

generate <- function(n) {
  lapply(seq_len(n), function(i) {
    zone <- sample.int(length(zones), 1L)
    kind <- sample(c("instant near", "local near", "instant", "local", "apia"), 1L,
      prob = c(0.35, 0.35, 0.1, 0.1, 0.1))
    tr <- transitions(zone)
    j <- sample.int(nrow(tr), 1L)
    delta <- sample(c(sample(-7200:7200, 1L), -1, 0, 1), 1L, prob = c(0.85, 0.05, 0.05, 0.05))
    switch(kind,
      "instant near" = encode_z(tr$at[[j]] + delta, zone, FALSE),
      # Local time near the transition: in local terms, the transition
      # is at at + before (the old clock) and at + after (the new one).
      "local near" = encode_z(tr$at[[j]] + sample(c(tr$before[[j]], tr$after[[j]]), 1L) + delta, zone, TRUE),
      instant = encode_z(round(stats::runif(1L, -6.9e9, 6.9e9)), zone, FALSE),
      local = encode_z(round(stats::runif(1L, -6.9e9, 6.9e9)), zone, TRUE),
      # 2011-12-29 to 2011-12-31 in Apia, local times.
      apia = encode_z(1325116800 + sample.int(3L * 86400L, 1L) - 1, 4L, TRUE)
    )
  })
}

describe <- function(bytes) {
  if (length(bytes) < 10L) {
    return(paste0("0x", paste(format(bytes), collapse = "")))
  }
  t <- readBin(bytes[1:8], "double", size = 8L, endian = "little")
  zone <- zones[[as.integer(bytes[[9L]]) %% 4L + 1L]]
  local <- as.integer(bytes[[10L]]) %% 2L == 1L
  if (!is.finite(t) || abs(t) > 7e9) {
    return(sprintf("%s s, %s", oracle::c_snprintf("%.17g", t), zone))
  }
  civil <- format(.POSIXct(floor(t), tz = "UTC"), "%Y-%m-%d %H:%M:%S")
  if (local) {
    sprintf("%s s: local %s in %s", oracle::c_snprintf("%.0f", floor(t)), civil, zone)
  } else {
    sprintf("%s s: %s UTC in %s", oracle::c_snprintf("%.0f", floor(t)), civil, zone)
  }
}
