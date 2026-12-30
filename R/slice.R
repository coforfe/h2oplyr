# Slices. Ungrouped slices use direct H2O row selection; grouped slices
# (h_group_by() or by =) number rows inside each group remotely.
.slice_groups <- function(.data, by, env) {
  if (is.null(by)) return(.data$groups)
  if (length(.data$groups)) stop("Use by on ungrouped input only.")
  .selection(.data$frame, by, env)
}
# Keep rows of a context, returned in group order (groups sorted by key).
.slice_context <- function(f, groups, keep, order = NULL, descending = FALSE) {
  ctx <- .window_context(f, groups)
  mask <- keep(ctx)
  ctx$frame <- ctx$frame[h2o::h2o.ifelse(is.na(mask), 0, mask), ]
  if (nrow(ctx$frame) && !is.null(order))
    ctx$frame <- .sort(ctx$frame, c(ctx$gid, order, ctx$id), c(FALSE, descending, FALSE))
  ctx$frame[, ctx$original]
}
h_slice_head <- function(.data, n = 6, by = NULL) {
  .data <- .tbl(.data); .count_arg(n)
  groups <- .slice_groups(.data, substitute(by), parent.frame())
  if (length(groups)) {
    .data$frame <- .slice_context(.data$frame, groups, function(ctx) .window_position(ctx$frame[[ctx$gid]]) <= n)
    return(.data)
  }
  .data$frame <- if (n == 0 || nrow(.data$frame) == 0) .empty(.data$frame) else .data$frame[seq_len(min(n, nrow(.data$frame))), ]
  .data
}
h_slice_tail <- function(.data, n = 6, by = NULL) {
  .data <- .tbl(.data); .count_arg(n)
  groups <- .slice_groups(.data, substitute(by), parent.frame())
  if (length(groups)) {
    .data$frame <- .slice_context(.data$frame, groups, function(ctx) {
      .window_position(ctx$frame[[ctx$gid]]) > .ctx_summary(quote(n()), ctx, baseenv(), list()) - n
    })
    return(.data)
  }
  total <- nrow(.data$frame); n <- min(n, total)
  .data$frame <- if (n) .data$frame[seq.int(total - n + 1, total), ] else .empty(.data$frame)
  .data
}
h_slice_sample <- function(.data, n = NULL, prop = NULL, replace = FALSE, seed = NULL, by = NULL) {
  .data <- .tbl(.data)
  if (!is.null(n) && !is.null(prop)) stop("Supply n or prop, not both.")
  if (!is.null(prop) && (length(prop) != 1L || is.na(prop) || !is.finite(prop) || prop < 0))
    stop("prop must be finite and nonnegative.")
  groups <- .slice_groups(.data, substitute(by), parent.frame())
  if (length(groups)) {
    if (.flag(replace, "replace")) stop("Grouped sampling with replacement is not supported.")
    if (is.null(prop)) { if (is.null(n)) n <- 1L; .count_arg(n) }
    .data$frame <- .slice_context(.data$frame, groups, function(ctx) {
      random <- if (is.null(seed)) h2o::h2o.runif(ctx$frame) else h2o::h2o.runif(ctx$frame, seed = seed)
      order <- .window_rank(random, ctx$frame[[ctx$gid]], FALSE, "first")
      if (is.null(prop)) order <= n
      else order <= h2o::h2o.floor(.ctx_summary(quote(n()), ctx, baseenv(), list()) * prop)
    })
    return(.data)
  }
  total <- nrow(.data$frame)
  if (!is.null(prop)) n <- floor(total * prop)
  if (is.null(n)) n <- 1L
  .count_arg(n)
  if (!replace && n > total) n <- total
  if (!n) return(h_slice_head(.data, 0))
  if (!total) stop("Cannot sample a nonzero number of rows from an empty frame.")
  f <- .data$frame
  if (!replace) {
    # Let H2O choose its random seed unless the caller supplies one.
    nm <- .tmp(f, ".hp_random")
    f[[nm]] <- if (is.null(seed)) h2o::h2o.runif(f) else h2o::h2o.runif(f, seed = seed)
    f <- .sort(f, nm)[seq_len(n), names(.data$frame)]
  } else {
    key <- .tmp(f, ".hp_row"); f[[key]] <- h2o::h2o.cumsum(.const(1, total))
    draws <- .const(1, n)
    random <- if (is.null(seed)) h2o::h2o.runif(draws) else h2o::h2o.runif(draws, seed = seed)
    draws[[key]] <- h2o::h2o.floor(random * total) + 1
    order <- .tmp(f, ".hp_draw"); draws[[order]] <- h2o::h2o.cumsum(.const(1, n))
    f <- h2o::h2o.merge(draws[, c(key, order)], f, by = key)
    f <- .sort(f, order)[, names(.data$frame)]
  }
  .data$frame <- f
  .data
}
.slice_extreme <- function(.data, col, n, with_ties, down, by, env) {
  .data <- .tbl(.data); .count_arg(n); .flag(with_ties, "with_ties")
  f <- .data$frame; .cols_exist(f, col)
  groups <- .slice_groups(.data, by, env)
  if (length(groups)) {
    method <- if (with_ties) "min" else "first"
    .data$frame <- .slice_context(f, groups, function(ctx) {
      .window_rank(ctx$frame[[col]], ctx$frame[[ctx$gid]], down, method) <= n
    }, order = col, descending = down)
    return(.data)
  }
  f <- f[!is.na(f[[col]]), ]
  n <- min(n, nrow(f))
  if (!n) { .data$frame <- .empty(f); return(.data) }
  f <- .sort(f, col, down)
  if (with_ties && n < nrow(f)) {
    # The cutoff row stays remote and is broadcast with a keyed join.
    key <- .tmp(f, ".hp_constant"); f[[key]] <- .const(1, nrow(f))
    threshold <- f[n, c(key, col)]; cutoff <- .tmp(f, ".hp_cutoff")
    names(threshold) <- c(key, cutoff)
    joined <- h2o::h2o.merge(f, threshold, by = key)
    keep <- if (down) joined[[col]] >= joined[[cutoff]] else joined[[col]] <= joined[[cutoff]]
    f <- .sort(joined[keep, names(.data$frame)], col, down)
  } else f <- f[seq_len(n), ]
  .data$frame <- f
  .data
}
h_slice_min <- function(.data, order_by, n = 1, with_ties = TRUE, by = NULL) {
  .slice_extreme(.data, as.character(substitute(order_by)), n, with_ties, FALSE, substitute(by), parent.frame())
}
h_slice_max <- function(.data, order_by, n = 1, with_ties = TRUE, by = NULL) {
  .slice_extreme(.data, as.character(substitute(order_by)), n, with_ties, TRUE, substitute(by), parent.frame())
}
