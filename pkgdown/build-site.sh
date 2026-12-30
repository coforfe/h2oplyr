#!/bin/sh
# Builds the bilingual site: English in docs/ and Spanish in docs/es/.
# Home, reference and news are made by pkgdown; the guide is the vignette's own
# page. A temporary local H2O cluster runs the examples and the guide, and is
# stopped at the end. Both editions are built at the same time.
#
# Usage, from any directory: sh pkgdown/build-site.sh [PORT]
# Requirements: Java, the h2o R package and pkgdown. Set PKGDOWN_LIB to an extra
# R library that contains pkgdown, if any.
set -eu
repo=$(cd "$(dirname "$0")/.." && pwd)
port=${1:-54399}
tmp=$(mktemp -d)
jar=$(Rscript -e 'cat(system.file("java", "h2o.jar", package = "h2o"))')
[ -n "$jar" ] || { echo "h2o.jar not found: install the h2o R package" >&2; exit 1; }

java -Xmx3g -jar "$jar" -ip 127.0.0.1 -port "$port" -name h2oplyr_pkgdown > "$tmp/cluster.log" 2>&1 &
java_pid=$!
trap 'kill "$java_pid" 2>/dev/null || true' EXIT INT TERM
Rscript - "$port" <<'WAIT'
up <- function(u) tryCatch({ suppressWarnings(readLines(u, n = 1L, warn = FALSE)); TRUE }, error = function(e) FALSE)
address <- sprintf("http://127.0.0.1:%s/3/Cloud", commandArgs(trailingOnly = TRUE))
for (i in 1:60) { if (up(address)) quit(status = 0); Sys.sleep(1) }
stop("The H2O cluster did not start")
WAIT

mkdir "$tmp/lib"
R CMD INSTALL --no-test-load --library="$tmp/lib" "$repo" > "$tmp/install.log" 2>&1
export R_LIBS="$tmp/lib${PKGDOWN_LIB:+:$PKGDOWN_LIB}" H2OPLYR_VIGNETTE_PORT="$port"
R_USER_CACHE_DIR="$tmp/cache-en" \
  Rscript "$repo/pkgdown/build-edition.R" "$repo" "$tmp/work-en" "$tmp/en" en "$port" > "$tmp/en.log" 2>&1 & en=$!
R_USER_CACHE_DIR="$tmp/cache-es" \
  Rscript "$repo/pkgdown/build-edition.R" "$repo" "$tmp/work-es" "$tmp/es" es "$port" > "$tmp/es.log" 2>&1 & es=$!
ok=0
wait "$en" || ok=1
wait "$es" || ok=1
[ "$ok" -eq 0 ] || { tail -25 "$tmp/en.log" "$tmp/es.log" >&2; exit 1; }

rm -rf "$repo/docs"
mv "$tmp/en" "$repo/docs"
mv "$tmp/es" "$repo/docs/es"
touch "$repo/docs/.nojekyll"
echo "BILINGUAL_SITE_DONE (logs: $tmp)"
