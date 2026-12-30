#!/bin/sh
# Builds the bilingual pkgdown site: English in docs/ and Spanish in docs/es/.
#
# A temporary local H2O cluster is started so that the help examples and the
# tutorial are executed; it is stopped when the script ends. The Spanish
# edition is built from a temporary copy in which README.md, the tutorial and
# _pkgdown.yml are replaced by the files in pkgdown/es/.
#
# Usage, from any directory:
#   sh pkgdown/build-site.sh [PORT]
# Requirements: Java, the h2o R package (its bundled h2o.jar is used) and
# pkgdown. Set PKGDOWN_LIB to an extra R library that contains pkgdown, if any.
set -eu
repo=$(cd "$(dirname "$0")/.." && pwd)
port=${1:-54399}
jar=$(Rscript -e 'cat(system.file("java", "h2o.jar", package = "h2o"))')
[ -n "$jar" ] || { echo "h2o.jar not found: install the h2o R package" >&2; exit 1; }
log=$(mktemp -t h2oplyr-cluster)

java -Xmx2g -jar "$jar" -ip 127.0.0.1 -port "$port" -name h2oplyr_pkgdown > "$log" 2>&1 &
java_pid=$!
trap 'kill "$java_pid" 2>/dev/null || true' EXIT INT TERM
echo "H2O cluster starting on port $port (log: $log)"

H2OPLYR_VIGNETTE_PORT="$port" Rscript - "$repo" "$port" "${PKGDOWN_LIB:-}" <<'EOF'
args <- commandArgs(trailingOnly = TRUE)
repo <- args[[1]]; port <- as.integer(args[[2]]); lib <- args[[3]]
if (nzchar(lib)) .libPaths(c(lib, .libPaths()))

ok <- FALSE
for (i in seq_len(90)) {
  ok <- tryCatch({
    suppressMessages(h2o::h2o.init(ip = "127.0.0.1", port = port, startH2O = FALSE))
    TRUE
  }, error = function(e) FALSE)
  if (ok) break
  Sys.sleep(2)
}
if (!ok) stop("The H2O cluster did not start on port ", port)
h2o::h2o.no_progress()

# English edition, built from scratch.
unlink(file.path(repo, "docs"), recursive = TRUE)
pkgdown::build_site(repo, new_process = FALSE, install = TRUE, preview = FALSE)

# Spanish edition, from a temporary copy with the Spanish sources.
tmp <- tempfile("h2oplyr-es-")
dir.create(tmp)
top <- setdiff(list.files(repo, all.files = TRUE, no.. = TRUE), c("docs", ".git"))
stopifnot(all(file.copy(file.path(repo, top), tmp, recursive = TRUE)))
es <- file.path(repo, "pkgdown", "es")
stopifnot(
  file.copy(file.path(es, "README.md"), file.path(tmp, "README.md"), overwrite = TRUE),
  file.copy(file.path(es, "h2oplyr-penguins.Rmd"),
            file.path(tmp, "vignettes", "h2oplyr-penguins.Rmd"), overwrite = TRUE),
  file.copy(file.path(es, "_pkgdown.yml"), file.path(tmp, "_pkgdown.yml"), overwrite = TRUE)
)
unlink(file.path(tmp, "pkgdown", "es"), recursive = TRUE)
pkgdown::build_site(tmp, new_process = FALSE, install = TRUE, preview = FALSE)

# The tutorial's "Source" link must point to the Spanish source in the repository.
for (page in c("h2oplyr-penguins.html", "h2oplyr-penguins.md")) {
  path <- file.path(tmp, "docs", "articles", page)
  if (file.exists(path)) {
    x <- readLines(path, encoding = "UTF-8", warn = FALSE)
    x <- gsub("vignettes/h2oplyr-penguins.Rmd", "pkgdown/es/h2oplyr-penguins.Rmd", x, fixed = TRUE)
    writeLines(x, path, useBytes = TRUE)
  }
}
dir.create(file.path(repo, "docs", "es"))
built <- list.files(file.path(tmp, "docs"), all.files = TRUE, no.. = TRUE, full.names = TRUE)
stopifnot(all(file.copy(built, file.path(repo, "docs", "es"), recursive = TRUE)))
unlink(tmp, recursive = TRUE)
cat("BILINGUAL_SITE_DONE\n")
EOF
