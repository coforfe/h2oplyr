.factor_keys <- function(f,cols) {
  for(nm in cols) if(h2o::h2o.ischaracter(f[[nm]])) f[[nm]] <- h2o::h2o.asfactor(f[[nm]])
  f
}
h_group_by <- function(.data, ..., .add = FALSE) {
  .data <- .tbl(.data)
  dots <- as.list(substitute(list(...)))[-1L]
  if(length(names(dots)) && any(nzchar(names(dots)))) stop("Renaming in h_group_by is not supported; use h_rename.")
  cols <- .selections(.data$frame,dots,parent.frame())
  .data$groups <- if(.add) union(.data$groups,cols) else cols
  .data
}
h_ungroup <- function(.data) { .data <- .tbl(.data); .data$groups <- character(); .data }
h_group_vars <- function(.data) .tbl(.data)$groups
.group_spec <- function(.data, by, env) {
  if(is.null(by)) return(.data$groups)
  if(length(.data$groups)) stop("Use .by on ungrouped input only.")
  .selection(.data$frame,by,env)
}
.agg_parse <- function(e, env) {
  if (!is.call(e)) stop("Use a supported aggregation call.")
  fn <- .call_name(e)
  if (fn == "n") {
    if (length(e) != 1L) stop("n() takes no arguments.")
    return(list(fn = "nrow", col = NULL, na = TRUE, arg = NULL))
  }
  if (!fn %in% setdiff(.agg_fns, "n")) stop("Unsupported aggregation: ", fn)
  args <- as.list(e)[-1L]
  labels <- names(args); if (is.null(labels)) labels <- rep("", length(args))
  value <- args[!nzchar(labels)]; extra <- args[nzchar(labels)]
  if (length(value) != 1L) stop(fn, "() summarizes exactly one column or expression.")
  if (length(extra) && any(names(extra) != "na.rm")) stop("Only na.rm is supported after the column argument.")
  na <- if (length(extra)) eval(extra[[1L]], env) else FALSE
  if (!is.logical(na) || length(na) != 1 || is.na(na)) stop("na.rm must be TRUE or FALSE.")
  arg <- value[[1L]]
  col <- if (is.symbol(arg)) as.character(arg) else if (is.character(arg) && length(arg) == 1L) arg else NULL
  list(fn = fn, col = col, na = na, arg = arg)
}
.aggregate <- function(f,groups,aggs,out_names,keyed=FALSE) {
  if(!length(aggs)) stop("At least one summary is required.")
  .valid_names(c(groups,out_names))
  f <- .factor_keys(f,groups)
  special <- vapply(aggs,function(a) a$fn=="n_distinct",logical(1))
  if(any(special) && length(groups) && !keyed) {
    # n_distinct() is joined back by group; H2O joins do not match missing
    # keys, so join on a numeric group ID and attach the key values after.
    ctx <- .window_context(f,groups)
    keys <- h2o::h2o.drop_duplicates(ctx$frame[,c(ctx$gid,groups)],ctx$gid)
    inner <- .aggregate(ctx$frame,ctx$gid,aggs,out_names,keyed=TRUE)
    out <- h2o::h2o.merge(keys,inner,by=ctx$gid)
    return(out[,c(groups,out_names)])
  }
  if(any(special)) {
    regular <- which(!special)
    out <- if(length(regular)) .aggregate(f,groups,aggs[regular],out_names[regular]) else if(length(groups)) h2o::h2o.drop_duplicates(f[,groups],groups) else NULL
    for(i in which(special)) {
      a <- aggs[[i]]; .cols_exist(f,a$col)
      keys <- union(groups,a$col)
      u <- h2o::h2o.drop_duplicates(.factor_keys(f[,keys],a$col),keys)
      marker <- .tmp(u,".hp_unique"); u[[marker]] <- if(a$na) !is.na(u[[a$col]]) else .const(1,nrow(u))
      one <- .aggregate(u,groups,list(list(fn="sum",col=marker,na=TRUE)),out_names[i])
      out <- if(is.null(out)) one else if(length(groups)) h2o::h2o.merge(out,one,by=groups,all.x=TRUE) else h2o::h2o.cbind(out,one)
    }
    return(out[,c(groups,out_names)])
  }
  synthetic <- !length(groups)
  if(synthetic) {
    key <- .tmp(f,".hp_global"); f[[key]] <- .const(1,nrow(f)); groups <- key
  }
  if(nrow(f)==0L) stop("Summaries of empty frames are not supported by this H2O adapter.")
  # Give each aggregation a private source column. H2O may sort aggregation
  # names internally; output names are recovered explicitly rather than by position.
  calls <- list(); sources <- character(); modes <- character()
  for(i in seq_along(aggs)) {
    a <- aggs[[i]]
    if(!is.null(a$col)) .cols_exist(f,a$col)
    src <- .tmp(f,".hp_value")
    f[[src]] <- if(a$fn=="nrow") .const(1,nrow(f)) else f[[a$col]]
    if(a$fn=="n_distinct" && h2o::h2o.ischaracter(f[[src]])) f[[src]] <- h2o::h2o.asfactor(f[[src]])
    fn <- switch(a$fn,n_distinct="count_unique",nrow="sum",a$fn)
    calls[[i]] <- call(fn,match(src,names(f)))
    sources[i] <- paste0(if(fn=="sd") "sdev" else fn,"_",src)
    modes[i] <- if(a$na) "rm" else "all"
  }
  cl <- as.call(c(list(quote(h2o::h2o.group_by),quote(f),by=groups),calls,
                  list(gb.control=list(na.methods=modes))))
  out <- eval(cl)
  actual <- setdiff(names(out),groups)
  # Public group_by emits operation_source names; enforce correspondence.
  if(!all(sources %in% actual)) stop("Unexpected H2O aggregation schema: ",paste(actual,collapse=", "))
  out <- out[,c(groups,sources)]
  names(out) <- c(groups,out_names)
  if(synthetic) out <- out[,out_names]
  out
}
h_summarize <- function(.data, ..., .by = NULL) {
  .data <- .tbl(.data)
  env <- parent.frame()
  groups <- .group_spec(.data, substitute(.by), env)
  dots <- as.list(substitute(list(...)))[-1L]
  f <- .data$frame
  aggs <- list(); agg_names <- character(); final <- character()
  inputs <- list(); post <- list()
  reserved <- c(names(f), names(dots))
  # Register one reduction; non-column arguments become temporary inputs.
  add <- function(a, name, env_i) {
    if (is.null(a$col) && a$fn != "nrow") {
      a$col <- .tmp(f, ".hp_input", c(reserved, names(inputs)))
      inputs[[a$col]] <<- list(expr = a$arg, env = env_i)
    } else if (!is.null(a$col) && !a$col %in% names(f)) {
      if (!is.symbol(a$arg)) .cols_exist(f, a$col)
      a$col <- .tmp(f, ".hp_input", c(reserved, names(inputs)))
      inputs[[a$col]] <<- list(expr = a$arg, env = env_i)
    }
    aggs[[length(aggs) + 1L]] <<- a[c("fn", "col", "na")]
    agg_names <<- c(agg_names, name)
    name
  }
  for (i in seq_along(dots)) {
    e <- dots[[i]]
    if (.call_name(e) == "h_across") {
      for (sp in .across_specs(e, f, env)) {
        add(list(fn = .agg_function(sp$fn), col = sp$col, na = FALSE, arg = as.name(sp$col)), sp$name, env)
        final <- c(final, sp$name)
      }
      next
    }
    name <- names(dots)[i]
    if (is.null(name) || is.na(name) || !nzchar(name)) stop("Name every summary.")
    if (.call_name(e) %in% .agg_fns) {
      add(.agg_parse(e, env), name, env)
    } else {
      # An expression of summaries, such as max(x) - min(x): reduce first,
      # then evaluate the expression on the one-row-per-group result.
      found <- FALSE
      rewrite <- function(z) {
        if (!is.call(z)) return(z)
        if (.call_name(z) %in% .agg_fns) {
          found <<- TRUE
          return(as.name(add(.agg_parse(z, env), .tmp(f, ".hp_summary", c(reserved, agg_names)), env)))
        }
        for (j in seq_along(z)[-1L]) if (!.is_empty_arg(z[[j]]) && !is.null(z[[j]])) z[[j]] <- rewrite(z[[j]])
        z
      }
      expr <- rewrite(e)
      if (!found) stop("Summary '", name, "' must use at least one supported reduction.")
      post[[name]] <- expr
    }
    final <- c(final, name)
  }
  if (length(inputs)) {
    contextual <- any(vapply(inputs, function(z) .needs_context(z$expr), logical(1)))
    if (contextual) {
      ctx <- .window_context(f, groups, reserved = names(inputs))
      for (nm in names(inputs)) ctx$frame[[nm]] <- .column(.ctx_eval(inputs[[nm]]$expr, ctx, inputs[[nm]]$env), ctx$frame)
      f <- ctx$frame
    } else {
      for (nm in names(inputs)) f[[nm]] <- .column(.eval_h2o(inputs[[nm]]$expr, f, inputs[[nm]]$env), f)
    }
  }
  out <- .aggregate(f, groups, aggs, agg_names)
  for (nm in names(post)) out[[nm]] <- .column(.eval_h2o(post[[nm]], out, env), out)
  .valid_names(c(groups, final))
  h2o_tbl(out[, c(groups, final)])
}
h_summarise <- h_summarize
h_count <- function(.data, ..., wt = NULL, sort = FALSE, name = "n", by = NULL) {
  .data <- .tbl(.data)
  dots <- as.list(substitute(list(...)))[-1L]
  groups <- union(.data$groups,.selections(.data$frame,dots,parent.frame()))
  if(!is.null(substitute(by))) groups <- union(groups,.selection(.data$frame,substitute(by),parent.frame()))
  w <- substitute(wt)
  agg <- if(is.null(w)) list(fn="nrow",col=NULL,na=TRUE) else list(fn="sum",col=as.character(w),na=TRUE)
  out <- h2o_tbl(.aggregate(.data$frame,groups,list(agg),name))
  if(sort) out$frame <- .sort(out$frame,name,TRUE)
  out
}
h_add_count <- function(.data, ..., wt = NULL, sort = FALSE, name = "n") {
  .data <- .tbl(.data)
  env <- parent.frame()
  if (!is.character(name) || length(name) != 1L || is.na(name) || !nzchar(name)) stop("name must be one column name.")
  if (name %in% names(.data$frame)) stop("Column '", name, "' already exists; choose another name.")
  groups <- union(.data$groups, .selections(.data$frame, as.list(substitute(list(...)))[-1L], env))
  w <- substitute(wt)
  expr <- if (is.null(w)) quote(n()) else call("sum", w, na.rm = TRUE)
  out <- .context_mutate(.data, list(list(name = name, expr = expr, env = env)), groups)
  if (.flag(sort, "sort")) out$frame <- .sort(out$frame, name, TRUE)
  out
}
h_group_keys <- function(.data) {
  .data <- .tbl(.data)
  if(!length(.data$groups)) return(h2o_tbl(.const(nrow(.data$frame),1)))
  f <- .factor_keys(.data$frame,.data$groups)
  h2o_tbl(h2o::h2o.drop_duplicates(f[,.data$groups],.data$groups))
}
h_nest_by <- function(.data, ...) {
  grouped <- eval(substitute(h_group_by(.data,...)),parent.frame())
  keys <- h_group_keys(grouped)
  if(!length(grouped$groups)) return(list(keys=keys,data=list(h_ungroup(.data))))
  f <- .factor_keys(.data$frame,grouped$groups)
  # A local list of remote handles, not a local list-column of observations.
  pieces <- lapply(seq_len(nrow(keys$frame)),function(i) h2o_tbl(h2o::h2o.merge(f,keys$frame[i,],by=grouped$groups)))
  list(keys=keys,data=pieces)
}
h_across <- function(.cols, .fns, .names = "{col}_{fn}") {
  structure(list(cols=substitute(.cols),fns=.fns,names=.names),class="h2o_across")
}
.across_specs <- function(e, f, env) {
  m <- match.call(h_across, e)
  if (is.null(m$.cols) || is.null(m$.fns)) stop("h_across() requires .cols and .fns.")
  cols <- .selection(f, m$.cols, env)
  fns <- eval(m$.fns, env)
  if (is.function(fns)) fns <- list(fn = fns)
  if (!is.list(fns) || !length(fns) || !all(vapply(fns, is.function, logical(1))))
    stop(".fns must be a function or named list of functions.")
  if (is.null(names(fns))) names(fns) <- paste0("fn", seq_along(fns))
  .valid_names(names(fns))
  template <- if (!is.null(m$.names)) eval(m$.names, env) else "{col}_{fn}"
  if (!is.character(template) || length(template) != 1L) stop(".names must be one string.")
  # Both the {col}/{fn} and the dplyr-style {.col}/{.fn} tokens are accepted.
  template <- gsub("{.col}", "{col}", gsub("{.fn}", "{fn}", template, fixed = TRUE), fixed = TRUE)
  out <- list()
  for (col in cols) for (nm in names(fns)) {
    name <- gsub("{col}", col, gsub("{fn}", nm, template, fixed = TRUE), fixed = TRUE)
    out[[length(out) + 1L]] <- list(col = col, fn = fns[[nm]], name = name)
  }
  .valid_names(vapply(out, `[[`, character(1), "name"))
  out
}
# Turn one across specification into an expression over its column. Known base
# functions map to supported calls; closures have their argument replaced.
.across_exprs <- function(e, f, env) {
  lapply(.across_specs(e, f, env), function(sp) {
    symbol <- as.name(sp$col)
    for (nm in c("abs", "sqrt", "log", "log2", "log10", "exp", "round", "floor", "ceiling", "trunc",
                 "nchar", "toupper", "tolower", "trimws", "as.numeric", "as.character", "as.factor", "is.na")) {
      if (identical(sp$fn, get(nm, baseenv()))) return(list(name = sp$name, expr = call(nm, symbol), env = env))
    }
    if (is.primitive(sp$fn)) stop("Use a one-argument function with supported H2O expressions.")
    params <- names(formals(sp$fn))
    if (length(params) != 1L) stop("Across mutation functions must have one argument.")
    expr <- do.call(substitute, list(body(sp$fn), structure(list(symbol), names = params)))
    list(name = sp$name, expr = expr, env = environment(sp$fn))
  })
}
.agg_function <- function(fn) {
  names <- c("mean","sum","min","max","sd","var","median")
  for(nm in names) {
    ref <- if(nm %in% c("sd","var","median")) getExportedValue("stats",nm) else get(nm,baseenv())
    if(identical(fn,ref) || identical(fn,getExportedValue("h2o",paste0("h2o.",nm)))) return(nm)
  }
  stop("Summary across supports mean, sum, min, max, sd, var and median functions.")
}
h_mutate_across <- function(.data, .cols, .fns, .names = "{col}_{fn}") {
  cl <- substitute(h_mutate(.data,h_across(.cols,.fns,.names)))
  eval(cl,parent.frame())
}
h_summarize_across <- function(.data, .cols, .fns, .names = "{col}_{fn}") {
  cl <- substitute(h_summarize(.data,h_across(.cols,.fns,.names)))
  eval(cl,parent.frame())
}
