# Builds one edition of the site. Called by build-site.sh:
#   Rscript build-edition.R REPO WORK OUT LANG PORT
args <- commandArgs(trailingOnly = TRUE)
repo <- args[[1]]; work <- args[[2]]; out <- args[[3]]; lang <- args[[4]]; port <- as.integer(args[[5]])
es <- file.path(repo, "pkgdown", "es")
top <- setdiff(list.files(repo, all.files = TRUE, no.. = TRUE), c("docs", ".git"))
dir.create(work, recursive = TRUE)
stopifnot(all(file.copy(file.path(repo, top), work, recursive = TRUE)))
unlink(file.path(work, "README.Rmd"))
if (lang == "es") stopifnot(
  file.copy(file.path(es, "README.md"), file.path(work, "README.md"), overwrite = TRUE),
  file.copy(file.path(es, "_pkgdown.yml"), file.path(work, "_pkgdown.yml"), overwrite = TRUE),
  file.copy(file.path(es, "h2oplyr-penguins.Rmd"),
            file.path(work, "vignettes", "h2oplyr-penguins.Rmd"), overwrite = TRUE))
unlink(file.path(work, "pkgdown", "es"), recursive = TRUE)

suppressMessages(h2o::h2o.init(ip = "127.0.0.1", port = port, startH2O = FALSE))
h2o::h2o.no_progress()
pkg <- pkgdown::as_pkgdown(work, override = list(destination = out))
pkgdown::init_site(pkg)
pkgdown::build_home(pkg, preview = FALSE)
pkgdown::build_reference(pkg, preview = FALSE, devel = FALSE)
pkgdown::build_news(pkg, preview = FALSE)
pkgdown::build_search(pkg)

# The guide is the vignette's own page, with its design, tabs and executed
# results, plus a thin bar that links back to the site.
page <- file.path(work, "vignettes", "h2oplyr-penguins.html")
rmarkdown::render(file.path(work, "vignettes", "h2oplyr-penguins.Rmd"), output_file = page, quiet = TRUE)
html <- readLines(page, encoding = "UTF-8", warn = FALSE)
text <- if (lang == "es") c("Inicio", "Referencia", "English", "../../articles/h2oplyr-penguins.html") else
  c("Home", "Reference", "Espa\u00f1ol", "../es/articles/h2oplyr-penguins.html")
bar <- sprintf(paste0(
  '<nav aria-label="h2oplyr" style="display:flex;flex-wrap:wrap;gap:6px 20px;padding:16px 0 0;font-size:14.5px;font-weight:600">',
  '<a href="../index.html">\u2190 h2oplyr \u00b7 %s</a><a href="../reference/index.html">%s</a>',
  '<a href="https://github.com/coforfe/h2oplyr">GitHub</a><a href="%s" style="margin-left:auto">%s</a></nav>'),
  text[1], text[2], text[4], text[3])
i <- grep("^<body", html)[1]
stopifnot(!is.na(i), !any(grepl("Code-only build|solo con c\u00f3digo", html[-seq_len(i)]) & grepl("box-warn", html[-seq_len(i)])))
dir.create(file.path(out, "articles"), showWarnings = FALSE)
writeLines(enc2utf8(append(html, enc2utf8(bar), after = i)),
           file.path(out, "articles", "h2oplyr-penguins.html"), useBytes = TRUE)
# /articles/ goes straight to the only guide.
writeLines(c('<!doctype html><meta charset="utf-8"><title>h2oplyr</title>',
  '<meta http-equiv="refresh" content="0; url=h2oplyr-penguins.html">',
  '<a href="h2oplyr-penguins.html">h2oplyr</a>'), file.path(out, "articles", "index.html"))
cat("EDITION_DONE", lang, "\n")
