print(gsub("^|$", "-", "ab")); print(gsub("^|$", "-", "ab", perl=TRUE)); print(gsub("^|b", "-", "ab")); print(gsub("$|^", "-", "ab"))
print(gregexpr("^|b", "ab")[[1]]); print(gregexpr("^|$", "ab")[[1]]); print(gregexpr("^|$$", "ab")[[1]]); print(gregexpr("(^)|$", "ab")[[1]])
print(gsub("^|$", "-", "\u00b5b"));print(gsub("^|$$", "-", "ab"))
