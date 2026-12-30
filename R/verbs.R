.filter_exprs <- function(dots) {
  if (!is.null(names(dots)) && any(nzchar(names(dots))))
    stop("Conditions must not be named; did you use = instead of ==?")
  dots
}
.filter_rows <- function(.data, exprs, by, env, out) {
  .data <- .tbl(.data)
  groups <- .group_spec(.data, by, env)
  exprs <- .filter_exprs(exprs)
  if (!length(exprs)) return(.data)
  f <- .data$frame
  if (any(vapply(exprs, .needs_context, logical(1)))) {
    .data$frame <- .context_filter(f, exprs, groups, env, out)
  } else {
    masks <- lapply(exprs, function(e) .column(.eval_h2o(e, f, env), f))
    .data$frame <- f[.filter_mask(masks, out), ]
  }
  .data
}
h_filter <- function(.data, ..., .by = NULL) {
  .filter_rows(.data, as.list(substitute(list(...)))[-1L], substitute(.by), parent.frame(), FALSE)
}
h_filter_out <- function(.data, ..., .by = NULL) {
  .filter_rows(.data, as.list(substitute(list(...)))[-1L], substitute(.by), parent.frame(), TRUE)
}
when_any <- function(...) {
  x <- list(...); if(!length(x)) stop("At least one condition is required.")
  Reduce(`|`,x)
}
when_all <- function(...) {
  x <- list(...); if(!length(x)) stop("At least one condition is required.")
  Reduce(`&`,x)
}
h_mutate <- function(.data, ..., .by = NULL) {
  .data <- .tbl(.data)
  env <- parent.frame()
  groups <- .group_spec(.data, substitute(.by), env)
  specs <- .mutate_specs(as.list(substitute(list(...)))[-1L], .data$frame, env)
  if (!length(specs)) return(.data)
  names_out <- vapply(specs, `[[`, character(1), "name")
  if (any(names_out %in% groups)) stop("Grouped mutation cannot overwrite grouping columns.")
  # Windows and summaries need positions and groups; plain row-wise
  # expressions give the same result with or without groups.
  if (any(vapply(specs, function(s) .needs_context(s$expr), logical(1))))
    return(.context_mutate(.data, specs, groups))
  for (s in specs) {
    value <- .eval_h2o(s$expr, .data$frame, s$env)
    if (is.null(value)) {
      if (s$name %in% names(.data$frame)) .data$frame <- .data$frame[, setdiff(names(.data$frame), s$name)]
    } else .data$frame[[s$name]] <- .column(value, .data$frame)
  }
  .data
}
h_transmute <- function(.data, ...) {
  .data <- .tbl(.data)
  dots <- as.list(substitute(list(...)))[-1L]
  .named(dots)
  # Pass the evaluated table and the unevaluated expressions to h_mutate().
  out <- eval(as.call(c(list(h_mutate, .data), dots)), parent.frame())
  out$frame <- out$frame[, union(out$groups, names(dots))]
  out
}
desc <- function(x) x
.sort <- function(f, cols, descending = rep(FALSE,length(cols)), na_last = TRUE) {
  if (!length(cols)) return(f)
  .cols_exist(f,cols)
  original <- names(f); ord <- list()
  # Safe temporary names also avoid h2o.arrange's parsing of names containing 'desc'.
  for (i in seq_along(cols)) {
    miss <- .tmp(f,".hp_na"); f[[miss]] <- is.na(f[[cols[i]]])
    key <- .tmp(f,".hp_key"); f[[key]] <- f[[cols[i]]]
    ord <- c(ord,list(if(na_last) as.name(miss) else call("desc",as.name(miss))),
             list(if(descending[i]) call("desc",as.name(key)) else as.name(key)))
  }
  cl <- as.call(c(list(quote(h2o::h2o.arrange),quote(f)),ord))
  eval(cl)[,original]
}
h_arrange <- function(.data, ..., na_last = TRUE) {
  .data <- .tbl(.data)
  dots <- as.list(substitute(list(...)))[-1L]
  down <- vapply(dots,function(e) is.call(e) && identical(e[[1L]],as.name("desc")),logical(1))
  cols <- vapply(seq_along(dots),function(i) as.character(if(down[i]) dots[[i]][[2L]] else dots[[i]]),character(1))
  .data$frame <- .sort(.data$frame,cols,down,na_last)
  .data
}
h_distinct <- function(.data, ..., .keep_all = FALSE) {
  .data <- .tbl(.data)
  dots <- as.list(substitute(list(...)))[-1L]
  cols <- if(length(dots)) .selections(.data$frame,dots,parent.frame()) else names(.data$frame)
  cols <- union(.data$groups,cols)
  if(!length(cols)) stop("Select at least one column.")
  f <- .factor_keys(.data$frame,cols)
  .data$frame <- h2o::h2o.drop_duplicates(f,cols,keep="first")
  if(!.keep_all) .data$frame <- .data$frame[,cols]
  .data
}
h_bind_rows <- function(...) {
  xs <- lapply(list(...),as_h2o)
  if(!length(xs)) stop("At least one frame is required.")
  nm <- names(xs[[1L]])
  if(any(!vapply(xs,function(x) setequal(names(x),nm),logical(1)))) stop("h_bind_rows requires identical column names.")
  h2o_tbl(Reduce(h2o::h2o.rbind,lapply(xs,function(x) x[,nm])))
}
h_bind_cols <- function(...) {
  xs <- lapply(list(...),as_h2o)
  if(!length(xs)) stop("At least one frame is required.")
  if(length(unique(vapply(xs,nrow,numeric(1))))!=1) stop("Row counts must match.")
  .valid_names(unlist(lapply(xs,names),use.names=FALSE))
  h2o_tbl(Reduce(h2o::h2o.cbind,xs))
}
