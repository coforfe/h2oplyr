\name{h_cummean}
\alias{h_cummean}
\title{Cumulative mean in row order}
\description{Row data remain in H2O. Base R handles expressions, column names, configuration and remote object handles. H2O may return schema metadata or scalar reductions to the client; no local table transformation is performed. Grouping comes from h_group_by() or a per-call .by. Within groups, windows, cumulative helpers and reductions restart for each group and may be combined in ordinary expressions, for example x - h_lag(x) or (x - mean(x)) / sd(x). Missing grouping keys form groups. Windows follow the input order within each group; output rows retain the original input order. Arrange by a complete ordering key first for reproducible windows. Group keys cannot be overwritten. Called directly on an H2O column, a window helper treats the whole column as one group. As in base R, a missing value makes the rest of its group missing. Grouped scans use a segmented doubling scan, so their cost grows with the logarithm of the largest group size.}
\usage{
h_cummean(x)
}
\arguments{
\item{x}{An H2OFrame, an h2o_tbl, or (for selection helpers) a character pattern or vector. Local tables are not accepted.}
}
\value{An H2OFrame expression (vector helpers return one column).}
\examples{
# Connect explicitly before running these examples:
# h2o::h2o.init(nthreads = 2, max_mem_size = "2G")
if (h2o_available()) {
  x <- h2o_tbl(h2o::h2o.uploadFile(
    system.file("extdata", "toy.csv", package = "h2oplyr"),
    col.types = c("numeric", "enum", "numeric", "numeric",
                  "string", "numeric", "numeric")))
  p <- h_penguins()
  v <- as_h2o(x)[, "y"]
  rows <- function(z, n) stopifnot(nrow(as_h2o(z)) == n)
  cols <- function(z, nm) stopifnot(identical(names(as_h2o(z)), nm))
  equal_sum <- function(z, value) stopifnot(isTRUE(all.equal(
    h2o::h2o.sum(z, na.rm = TRUE), value, check.attributes = FALSE)))
  {
      equal_sum(h_cummean(v), 135)
      z <- h_mutate(x, m = h_cummean(y), .by = grp)
      equal_sum(as_h2o(z)[, "m"], 195)
  }
}
}
