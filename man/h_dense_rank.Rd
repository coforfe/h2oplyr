\name{h_dense_rank}
\alias{h_dense_rank}
\title{Rank numeric values without gaps after ties}
\description{Row data remain in H2O. Base R handles expressions, column names, configuration and remote object handles. H2O may return schema metadata or scalar reductions to the client; no local table transformation is performed. Grouping comes from h_group_by() or a per-call .by. Within groups, windows, cumulative helpers and reductions restart for each group and may be combined in ordinary expressions, for example x - h_lag(x) or (x - mean(x)) / sd(x). Missing grouping keys form groups. Windows follow the input order within each group; output rows retain the original input order. Arrange by a complete ordering key first for reproducible windows. Group keys cannot be overwritten. Called directly on an H2O column, a window helper treats the whole column as one group. Only numeric columns are supported. Minimum ranks give ties the smallest position (1, 2, 2, 4); dense ranks leave no gaps (1, 2, 2, 3); percent ranks are (min_rank - 1) / (n - 1); cumulative distribution is the proportion of values less than or equal to the current one. Missing values receive NA and do not count in n. desc(x) reverses the ranking direction. Ranks are computed using remote sorting, aggregation and joins.}
\usage{
h_dense_rank(x)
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
      equal_sum(h_dense_rank(as_h2o(x)[, "x"]), 15)
      z <- h_mutate(x, r = h_dense_rank(y), .by = grp)
      equal_sum(as_h2o(z)[, "r"], 9)
  }
}
}
