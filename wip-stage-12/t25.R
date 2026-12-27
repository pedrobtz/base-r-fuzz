f <- function(p, s, ic = TRUE) cat(sprintf("%-16s %-4s icase=%d tre %s  perl %s\n", p, s, ic, grepl(p, s, ignore.case = ic), grepl(p, s, ignore.case = ic, perl = TRUE)))
f("[^[:lower:]]", "b"); f("[^a[:lower:]]", "b"); f("[^x[:lower:]]", "b"); f("[^[:lower:]a]", "b"); f("[^a[:lower:]]", "B"); f("[^a[:lower:]]", "b", FALSE)
f("[^a[:digit:]]", "1"); f("[^a[:digit:]]", "1", FALSE); f("[^ab[:digit:]]", "1", FALSE); f("[^b[:digit:]]", "1", FALSE); f("[^b[:digit:]]", "c", FALSE)
f("[^*1-a[:lower:]]", "b"); f("[^1-a]", "b", FALSE)
