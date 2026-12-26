#!/usr/bin/env bash
# Stage 10: R-devel built with AddressSanitizer and UndefinedBehaviorSanitizer,
# for .github/workflows/sanitised.yml.
#
#   scripts/sanitised-r.sh deps        # the compilers and R's build libraries
#   scripts/sanitised-r.sh checkout    # clone trunk, print its svn revision
#   scripts/sanitised-r.sh build       # build the clone and install it
#
# Trunk comes from r-devel/r-svn, the GitHub mirror of R's svn, whose
# commits name their revision ("git-svn-id: .../R/trunk@91162"):
# svn.r-project.org refused the checkout from GitHub's runners.
#
# Why R is built here: PLAN.md names rocker/r-devel-san, which is current
# (pushed 2026-12-22) but has built R with UBSan only since 2018
# (rocker-org/r-devel-san 7ff2a213, "changed to -fsanitize=undefined
# removing address"). r-hub's clang-asan and gcc-asan link R with the
# sanitizer runtimes but do not instrument R's own code (their config has
# no -fsanitize in CFLAGS), and wch/r-debug was last pushed in 2025-08.
#
# The configuration is CRAN's gcc-ASAN one (BDR's memtests README,
# https://www.stats.ox.ac.uk/pub/bdr/memtests/README.txt), with these
# differences:
# - gcc 14, Ubuntu 24.04's, where CRAN has gcc 16 on Fedora 44;
# - -fsanitize=float-cast-overflow added: gcc leaves it out of
#   -fsanitize=undefined, and WRE 4.3.4 names out-of-range coercion as
#   undefined behaviour worth finding; float-divide-by-zero stays out, as
#   WRE says it "is undesirable for use with R";
# - -fsanitize-recover=address, so that ASan reports and goes on
#   (ASAN_OPTIONS=halt_on_error=0); UBSan recovers by default;
# - no LTO, which only makes the build slower.
# Fortran is not instrumented, as on CRAN.
set -euo pipefail

prefix=${R_SAN_PREFIX:-/opt/R-san}
source_dir=${R_SAN_SOURCE:-/opt/R-src}
san="-fsanitize=address,undefined,bounds-strict,float-cast-overflow -fsanitize-recover=address -fno-omit-frame-pointer"

case "${1:-}" in
  deps)
    sudo apt-get update -qq
    sudo apt-get install -y --no-install-recommends \
      gcc-14 g++-14 gfortran-14 \
      libreadline-dev libpcre2-dev libcurl4-openssl-dev libbz2-dev \
      liblzma-dev zlib1g-dev libzstd-dev libdeflate-dev libicu-dev
    ;;
  checkout)
    sudo rm -rf "$source_dir"
    sudo mkdir -p "$source_dir"
    sudo chown "$(id -u):$(id -g)" "$source_dir"
    git clone -q --depth 1 https://github.com/r-devel/r-svn.git "$source_dir"
    git -C "$source_dir" log -1 --format=%B | sed -n -E 's|^git-svn-id: .*/trunk@([0-9]+) .*$|\1|p'
    ;;
  build)
    sudo mkdir -p "$prefix"
    sudo chown "$(id -u):$(id -g)" "$prefix"
    cd "$source_dir"
    # What `make svnonly` reads when this is not an svn checkout.
    rev=$(git log -1 --format=%B | sed -n -E 's|^git-svn-id: .*/trunk@([0-9]+) .*$|\1|p')
    {
      echo "Revision: $rev"
      echo "Last Changed Date: $(TZ=GMT git log -1 --format=%cd --date=format-local:%Y-%m-%d)"
    } > SVNINFO
    cat > config.site <<EOF
CC="gcc-14 $san"
CXX="g++-14 $san"
CFLAGS="-g -O2 -Wall -pedantic -mtune=native -Wno-stringop-truncation -Wno-alloc-size-larger-than"
CXXFLAGS="-g -O2 -Wall -pedantic -mtune=native -Wno-ignored-attributes -Wno-deprecated-declarations -Wno-stringop-truncation -Wno-alloc-size-larger-than"
FC=gfortran-14
FFLAGS="-g -O2 -mtune=native"
MAIN_LDFLAGS="-fsanitize=address,undefined -pthread"
EOF
    ./configure --prefix="$prefix" --enable-R-shlib --without-recommended-packages \
      --with-x=no --disable-java
    # R's build runs the new R to make its packages: what the sanitizers
    # say then is kept, as reports outside any harness.
    make -j"$(nproc)" 2>&1 | tee make.log
    make install
    grep -E "runtime error:|ERROR: AddressSanitizer" make.log > "$prefix/build-reports.txt" || true
    ;;
  *)
    echo "usage: sanitised-r.sh deps | checkout | build" >&2
    exit 2
    ;;
esac
