\name{h_slice_max}
\alias{h_slice_max}
\title{Keep rows with the largest values}
\description{Row data remain in H2O. Base R handles expressions, column names, configuration and remote object handles. H2O may return schema metadata or scalar reductions to the client; no local table transformation is performed. Operations use current frame order. Grouped input (h_group_by() or by =) slices each group and returns the groups in key order. Missing ordering values are excluded from h_slice_min and h_slice_max; grouped versions require a numeric ordering column. Sampling uses H2O random columns; sampling with replacement uses a remote draw-index join and is available for ungrouped input only.}
\usage{
h_slice_max(.data, order_by, n = 1, with_ties = TRUE, by = NULL)
}
\arguments{
\item{.data}{An h2o_tbl. Its frame remains on the H2O cluster.}
\item{order_by}{One unquoted ordering column.}
\item{n}{A nonnegative integer row count or shift distance.}
\item{with_ties}{Include all rows tied at the selected cutoff. Missing ordering values are excluded.}
\item{by}{Join column names; a named character vector maps left names to right names. For h_count, an optional additional grouping selection. For slices, a per-call grouping selection on ungrouped input.}
}
\value{An h2o_tbl holding a remote H2OFrame; inspection helpers return it invisibly.}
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
      equal_sum(as_h2o(h_slice_max(x, y, n = 2))[, "y"], 110)
  }
}
}
