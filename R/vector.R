# Conditional choice that keeps categorical labels. h2o.ifelse() returns
# integer codes when a branch is a categorical column, and rejects string
# columns, so labels are matched to positions in a shared domain through a
# small remote lookup frame, chosen as numbers and joined back to labels.
.is_categorical <- function(z) inherits(z, "H2OFrame") && (h2o::h2o.isfactor(z) || h2o::h2o.ischaracter(z))
.ifelse <- function(cond, yes, no) {
  if (!.is_categorical(yes) && !.is_categorical(no)) return(h2o::h2o.ifelse(cond, yes, no))
  labels <- function(z) {
    if (inherits(z, "H2OFrame")) {
      if (!.is_categorical(z)) stop("Cannot combine categorical and numeric columns in one result.")
      return(unlist(h2o::h2o.levels(h2o::h2o.asfactor(z)), use.names = FALSE))
    }
    if (length(z) == 1L && is.na(z)) return(character())
    if (!is.character(z) || length(z) != 1L) stop("Combine categorical columns with character values only.")
    z
  }
  domain <- unique(c(labels(yes), labels(no)))
  if (!length(domain)) return(h2o::h2o.ifelse(cond, NA, NA))
  # Remote lookup frame: label -> position in the shared domain.
  lookup <- Reduce(h2o::h2o.rbind, lapply(domain, function(u) .const(u, 1)))
  names(lookup) <- ".hp_label"
  lookup[[".hp_code"]] <- .row_sequence(length(domain))
  n <- nrow(cond)
  rows <- .row_sequence(n)
  code <- function(z) {
    if (!inherits(z, "H2OFrame")) return(if (is.na(z)) NA else match(z, domain))
    left <- h2o::h2o.cbind(rows, h2o::h2o.asfactor(z))
    names(left) <- c(".hp_row", ".hp_label")
    .sort(h2o::h2o.merge(left, lookup, by = ".hp_label", all.x = TRUE), ".hp_row")[[".hp_code"]]
  }
  codes <- h2o::h2o.ifelse(cond, code(yes), code(no))
  left <- h2o::h2o.cbind(rows, h2o::h2o.ifelse(is.na(codes), 0, codes))
  names(left) <- c(".hp_row", ".hp_code")
  .sort(h2o::h2o.merge(left, lookup, by = ".hp_code", all.x = TRUE), ".hp_row")[[".hp_label"]]
}
h_if_else <- function(condition, true_val, false_val, missing = NA) {
  if (!inherits(condition, "H2OFrame")) stop("condition must be an H2O column.")
  out <- .ifelse(h2o::h2o.ifelse(is.na(condition), 0, condition), true_val, false_val)
  if (length(missing) == 1L && !inherits(missing, "H2OFrame") && is.na(missing)) .replace_rows(out, is.na(condition))
  else .ifelse(is.na(condition), missing, out)
}
h_between <- function(x, left, right) { as_h2o(x) >= left & as_h2o(x) <= right }
h_coalesce <- function(...) {
  xs <- list(...)
  if (!length(xs) || !inherits(xs[[1L]], "H2OFrame")) stop("The first argument must be an H2O column.")
  out <- xs[[1L]]
  for (x in xs[-1L]) out <- .ifelse(is.na(out), x, out)
  out
}
h_case_when <- function(..., .default = NA) {
  clauses <- as.list(substitute(list(...)))[-1L]
  env <- parent.frame()
  values <- lapply(clauses,function(z) {
    if(!is.call(z)||!identical(z[[1L]],as.name("~"))) stop("Use condition ~ value.")
    list(cond=.eval_h2o(z[[2L]],NULL,env),value=.eval_h2o(z[[3L]],NULL,env))
  })
  out <- .default
  for(z in rev(values)) {
    if(isTRUE(z$cond)) out <- z$value
    else out <- .ifelse(h2o::h2o.ifelse(is.na(z$cond),0,z$cond),z$value,out)
  }
  out
}
h_replace_na <- function(x,replace) {
  if(inherits(x,"h2o_tbl")) {
    if(!is.list(replace)) stop("For a table use a named list of replacements.")
    .named(replace); .cols_exist(x$frame,names(replace))
    for(nm in names(replace)) x$frame[[nm]] <- h_coalesce(x$frame[[nm]],replace[[nm]])
    return(x)
  }
  h_coalesce(as_h2o(x),replace)
}
h_replace_na_cols <- function(.data,replace,...) {
  .data <- .tbl(.data)
  cols <- .selections(.data$frame,as.list(substitute(list(...)))[-1L],parent.frame())
  for(nm in cols) .data$frame[[nm]] <- h_coalesce(.data$frame[[nm]],replace)
  .data
}
h_drop_na <- function(.data,...) {
  .data <- .tbl(.data)
  dots <- as.list(substitute(list(...)))[-1L]
  cols <- if(length(dots)) .selections(.data$frame,dots,parent.frame()) else names(.data$frame)
  if(!length(cols)) return(.data)
  mask <- Reduce(`&`,lapply(cols,function(nm) !is.na(.data$frame[[nm]])))
  .data$frame <- .data$frame[mask,]
  .data
}
h_na_if <- function(x, y) .replace_rows(as_h2o(x), as_h2o(x) == y)
.shift <- function(x,n,default,lead) {
  x <- as_h2o(x); .count_arg(n)
  if(ncol(x)!=1L) stop("Use one H2O column.")
  total <- nrow(x)
  if(n==0||total==0) return(x)
  n <- min(n,total)
  pad <- x[seq_len(n),]
  pad[,1L] <- default
  names(pad) <- names(x)
  if(n==total) return(pad)
  keep <- if(lead) x[seq.int(n+1,total),] else x[seq_len(total-n),]
  if(lead) h2o::h2o.rbind(keep,pad) else h2o::h2o.rbind(pad,keep)
}
h_lag <- function(x,n=1,default=NA) .shift(x,n,default,FALSE)
h_lead <- function(x,n=1,default=NA) .shift(x,n,default,TRUE)
h_cumsum <- function(x) h2o::h2o.cumsum(as_h2o(x))
h_cummax <- function(x) h2o::h2o.cummax(as_h2o(x))
h_cummin <- function(x) h2o::h2o.cummin(as_h2o(x))
h_cummean <- function(x) {
  x <- as_h2o(x)
  h2o::h2o.cumsum(x) / .row_sequence(nrow(x))
}
h_fill <- function(.data, ..., .by = NULL, .direction = c("down", "up", "downup", "updown")) {
  .data <- .tbl(.data)
  direction <- match.arg(.direction)
  env <- parent.frame()
  groups <- .group_spec(.data, substitute(.by), env)
  cols <- .selections(.data$frame, as.list(substitute(list(...)))[-1L], env)
  if (!length(cols)) return(.data)
  # Grouped and ungrouped fills share one context: values never cross groups.
  ctx <- .window_context(.data$frame, groups)
  gid <- ctx$frame[[ctx$gid]]
  for (nm in cols) ctx$frame[[nm]] <- .window_fill(ctx$frame[[nm]], gid, direction)
  .data$frame <- .finish_context(ctx)
  .data
}
