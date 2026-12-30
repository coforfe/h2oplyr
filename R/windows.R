# Grouped evaluation context. Input positions, group IDs, windows and
# per-group summaries are remote H2O columns; R only rewrites expressions.
.window_fns <- c("h_lag", "h_lead", "h_roll_mean", "h_row_number",
                 "h_min_rank", "h_dense_rank", "h_percent_rank", "h_cume_dist",
                 "h_cumsum", "h_cummax", "h_cummin", "h_cummean")
.rank_fns <- c("h_min_rank", "h_dense_rank", "h_percent_rank", "h_cume_dist")
.agg_fns <- c("mean", "sum", "min", "max", "sd", "var", "median", "n", "n_distinct")

.call_name <- function(e) {
  if (!is.call(e) || !is.symbol(e[[1L]])) return("")
  as.character(e[[1L]])
}
.is_empty_arg <- function(e) is.symbol(e) && !nzchar(as.character(e))
# TRUE when an expression contains a window or summary call, which must be
# evaluated in a (possibly grouped) context rather than row by row.
.needs_context <- function(e) {
  if (!is.call(e)) return(FALSE)
  if (.call_name(e) %in% c(.window_fns, .agg_fns)) return(TRUE)
  for (i in seq_along(e)[-1L]) {
    z <- e[[i]]
    if (!.is_empty_arg(z) && .needs_context(z)) return(TRUE)
  }
  FALSE
}
.flag <- function(x, name) {
  if (!is.logical(x) || length(x) != 1L || is.na(x)) stop(name, " must be TRUE or FALSE.")
  x
}
.window_numeric <- function(x) {
  x <- as_h2o(x)
  if (ncol(x) != 1L || !h2o::h2o.isnumeric(x)) stop("Use one numeric H2O column.")
  x
}
.row_sequence <- function(n) {
  if (!n) return(.const(0, 0))
  h2o::h2o.cumsum(.const(1, n))
}
.same_group <- function(a, b) {
  h2o::h2o.ifelse(is.na(a) | is.na(b), is.na(a) & is.na(b), a == b)
}
# Sort by group keys and input position, then number the groups. Missing keys
# form their own groups. `reserved` protects user output names.
.window_context <- function(f, groups, reserved = character()) {
  original <- names(f)
  id <- .tmp(f, ".hp_input_row", reserved); f[[id]] <- .row_sequence(nrow(f))
  keys <- character()
  for (g in groups) {
    key <- .tmp(f, ".hp_group_key", reserved)
    f[[key]] <- if (h2o::h2o.ischaracter(f[[g]])) h2o::h2o.asfactor(f[[g]]) else f[[g]]
    keys <- c(keys, key)
  }
  sorted <- length(keys) > 0L && nrow(f) > 0L
  if (sorted) f <- .sort(f, c(keys, id))
  gid <- .tmp(f, ".hp_group_id", reserved)
  if (!sorted) f[[gid]] <- .const(1, nrow(f))
  else {
    same <- Reduce(`&`, lapply(keys, function(k) .same_group(f[[k]], h_lag(f[[k]]))))
    start <- (.row_sequence(nrow(f)) == 1) | !same
    f[[gid]] <- h2o::h2o.cumsum(start)
  }
  if (length(keys)) f <- f[, setdiff(names(f), keys)]
  list(frame = f, id = id, gid = gid, original = original, sorted = sorted,
       grouped = length(groups) > 0L, reserved = reserved)
}
# Restore the input row order and drop helper columns.
.finish_context <- function(ctx, keep = ctx$original) {
  f <- ctx$frame
  if (ctx$sorted && nrow(f)) f <- .sort(f, ctx$id)
  f[, keep]
}
.window_position <- function(gid) {
  n <- nrow(gid)
  pos <- .row_sequence(n)
  if (!n) return(pos)
  start <- (pos == 1) | !.same_group(gid, h_lag(gid))
  pos - h2o::h2o.cummax(h2o::h2o.ifelse(start, pos, 0)) + 1
}
.window_shift <- function(x, gid, n, default, lead) {
  .count_arg(n)
  if (n == 0 || nrow(x) == 0) return(x)
  shifted <- .shift(x, n, default, lead)
  other <- .shift(gid, n, NA, lead)
  .replace_rows(shifted, !.same_group(gid, other), default)
}
# Set the rows where `drop` is TRUE to `value`. Row assignment keeps
# categorical labels (h2o.ifelse() would return integer codes); binding the
# mask first gives both columns a compatible layout.
.replace_rows <- function(x, drop, value = NA) {
  name <- names(x)
  both <- h2o::h2o.cbind(x, h2o::h2o.ifelse(is.na(drop), 0, drop))
  names(both) <- c(".hp_value", ".hp_drop")
  both[both[[".hp_drop"]] == 1, ".hp_value"] <- value
  out <- both[[".hp_value"]]
  names(out) <- name
  out
}
.window_roll <- function(x, gid, k, partial, na.rm) {
  x <- .window_numeric(x); .count_arg(k)
  if (k < 1) stop("k must be a positive integer.")
  .flag(partial, "partial"); .flag(na.rm, "na.rm")
  total <- nrow(x)
  if (!total) return(x)
  sum <- .const(0, total); count <- .const(0, total); slots <- .const(0, total)
  for (offset in seq_len(min(k, total)) - 1) {
    value <- h_lag(x, offset)
    member <- .same_group(gid, h_lag(gid, offset))
    observed <- member & !is.na(value)
    sum <- sum + h2o::h2o.ifelse(observed, value, 0)
    count <- count + observed
    slots <- slots + member
  }
  out <- h2o::h2o.ifelse(count > 0, sum / count, NA)
  if (!na.rm) out <- h2o::h2o.ifelse(count == slots, out, NA)
  if (!partial) out <- h2o::h2o.ifelse(slots == k, out, NA)
  out
}
# Ranks: "min" (ties share the smallest rank), "first" (ties broken by
# position), "dense" (no gaps), "percent" and "cume" (relative ranks).
.window_rank <- function(x, gid, descending, method = "min") {
  x <- .window_numeric(x)
  n <- nrow(x)
  if (!n) return(.const(NA_real_, 0))
  f <- h2o::h2o.cbind(gid, .row_sequence(n), x)
  names(f) <- c(".wg", ".wi", ".wv")
  valid <- f[!is.na(f[[".wv"]]), ]
  if (!nrow(valid)) return(.const(NA_real_, n))
  if (method == "dense") {
    ranks <- h2o::h2o.drop_duplicates(valid[, c(".wg", ".wv")], c(".wg", ".wv"))
    ranks <- .sort(ranks, c(".wg", ".wv"), c(FALSE, descending))
    ranks[[".wr"]] <- .window_position(ranks[[".wg"]])
    by <- c(".wg", ".wv")
  } else {
    sorted <- .sort(valid, c(".wg", ".wv", ".wi"), c(FALSE, descending, FALSE))
    sorted[[".wr"]] <- .window_position(sorted[[".wg"]])
    if (method == "first") {
      ranks <- sorted[, c(".wi", ".wr")]
      by <- ".wi"
    } else {
      fn <- if (method == "cume") "max" else "min"
      ranks <- .aggregate(sorted, c(".wg", ".wv"), list(list(fn = fn, col = ".wr", na = TRUE)), ".wr")
      by <- c(".wg", ".wv")
      if (method %in% c("percent", "cume")) {
        counts <- .aggregate(valid, ".wg", list(list(fn = "nrow", col = NULL, na = TRUE)), ".wn")
        ranks <- h2o::h2o.merge(ranks, counts, by = ".wg")
        ranks[[".wr"]] <- if (method == "percent") (ranks[[".wr"]] - 1) / (ranks[[".wn"]] - 1)
                          else ranks[[".wr"]] / ranks[[".wn"]]
        ranks <- ranks[, c(".wg", ".wv", ".wr")]
      }
    }
  }
  out <- h2o::h2o.merge(f, ranks, by = by, all.x = TRUE)
  .sort(out, ".wi")[[".wr"]]
}
# Cumulative sum, maximum, minimum and mean. Ungrouped input uses the native
# H2O scans; grouped input uses a segmented doubling scan over sorted groups,
# so each group restarts and a missing value only affects its own group.
.window_cum <- function(x, gid, op, grouped) {
  x <- .window_numeric(x)
  n <- nrow(x)
  if (!n) return(x)
  if (!grouped) {
    return(switch(op, sum = h2o::h2o.cumsum(x), max = h2o::h2o.cummax(x),
                  min = h2o::h2o.cummin(x), mean = h2o::h2o.cumsum(x) / .row_sequence(n)))
  }
  pos <- .window_position(gid)
  if (op == "mean") return(.window_cum(x, gid, "sum", TRUE) / pos)
  seen <- is.na(x)
  current <- h2o::h2o.ifelse(seen, 0, x)
  size <- h2o::h2o.max(pos)
  step <- 1
  while (step < size) {
    member <- .same_group(gid, h_lag(gid, step))
    other <- h_lag(current, step)
    combined <- switch(op, sum = current + other,
                       max = h2o::h2o.ifelse(other > current, other, current),
                       min = h2o::h2o.ifelse(other < current, other, current))
    current <- h2o::h2o.ifelse(member, combined, current)
    seen <- h2o::h2o.ifelse(member, seen | h_lag(seen, step), seen)
    step <- step * 2
  }
  h2o::h2o.ifelse(seen, NA, current)
}
# Fill within groups: a value is carried only from the same group.
.window_fill <- function(x, gid, direction) {
  n <- nrow(x)
  if (!n) return(x)
  if (direction %in% c("downup", "updown")) {
    first <- if (direction == "downup") "down" else "up"
    second <- if (direction == "downup") "up" else "down"
    return(.window_fill(.window_fill(x, gid, first), gid, second))
  }
  method <- if (direction == "down") "forward" else "backward"
  fill <- function(z) h2o::h2o.fillna(z, method = method, axis = 2, maxlen = as.integer(n))
  if (!h2o::h2o.isnumeric(x)) {
    # h2o.fillna() returns codes for categorical columns: fill the source row
    # position instead and look the labelled value up with a remote join.
    pos <- .row_sequence(n)
    source <- fill(h2o::h2o.ifelse(is.na(x), NA, pos))
    left <- h2o::h2o.cbind(pos, h2o::h2o.ifelse(is.na(source), 0, source))
    names(left) <- c(".hp_row", ".hp_source")
    right <- h2o::h2o.cbind(pos, x, gid)
    names(right) <- c(".hp_source", ".hp_value", ".hp_source_group")
    looked_up <- .sort(h2o::h2o.merge(left, right, by = ".hp_source", all.x = TRUE), ".hp_row")
    out <- looked_up[[".hp_value"]]; names(out) <- names(x)
    carried <- looked_up[[".hp_source_group"]]
    return(.replace_rows(out, is.na(carried) | carried != gid))
  }
  carried <- fill(h2o::h2o.ifelse(is.na(x), NA, gid))
  # A value carried from another group is reset to missing.
  .replace_rows(fill(x), is.na(carried) | carried != gid)
}

# Evaluate one expression in a context. Window and summary calls are computed
# first, bound to private names and then combined by the row-wise interpreter.
.ctx_eval <- function(e, ctx, env, bindings = list()) {
  bound <- bindings
  rewrite <- function(z) {
    if (!is.call(z)) return(z)
    fn <- .call_name(z)
    if (fn %in% c(.window_fns, .agg_fns)) {
      value <- if (fn %in% .window_fns) .ctx_window(z, ctx, env, bound) else .ctx_summary(z, ctx, env, bound)
      nm <- .tmp(ctx$frame, ".hp_bound", names(bound))
      bound[[nm]] <<- .column(value, ctx$frame)
      return(as.name(nm))
    }
    for (i in seq_along(z)[-1L]) {
      if (!.is_empty_arg(z[[i]]) && !is.null(z[[i]])) z[[i]] <- rewrite(z[[i]])
    }
    z
  }
  .eval_h2o(rewrite(e), ctx$frame, env, bound)
}
.ctx_window <- function(e, ctx, env, bindings) {
  fn <- .call_name(e)
  fun <- get(fn, envir = environment(.ctx_window))
  args <- as.list(match.call(definition = fun, call = e))[-1L]
  gid <- ctx$frame[[ctx$gid]]
  if (fn == "h_row_number") return(.window_position(gid))
  if (is.null(args$x)) stop(fn, "() requires a column or expression.")
  source <- args$x; down <- FALSE
  if (fn %in% .rank_fns && .call_name(source) == "desc") {
    if (length(source) != 2L) stop("desc() requires one column.")
    down <- TRUE; source <- source[[2L]]
  }
  x <- .column(.ctx_eval(source, ctx, env, bindings), ctx$frame)
  scalar <- function(name, default) {
    if (!name %in% names(args)) return(default)
    value <- .eval_h2o(args[[name]], NULL, env)
    if (!is.atomic(value) || length(value) != 1L) stop(name, " must be a scalar.")
    value
  }
  switch(fn,
    h_lag = .window_shift(x, gid, scalar("n", 1), scalar("default", NA), FALSE),
    h_lead = .window_shift(x, gid, scalar("n", 1), scalar("default", NA), TRUE),
    h_roll_mean = .window_roll(x, gid, scalar("k", 3), scalar("partial", TRUE), scalar("na.rm", FALSE)),
    h_min_rank = .window_rank(x, gid, down, "min"),
    h_dense_rank = .window_rank(x, gid, down, "dense"),
    h_percent_rank = .window_rank(x, gid, down, "percent"),
    h_cume_dist = .window_rank(x, gid, down, "cume"),
    h_cumsum = .window_cum(x, gid, "sum", ctx$grouped),
    h_cummax = .window_cum(x, gid, "max", ctx$grouped),
    h_cummin = .window_cum(x, gid, "min", ctx$grouped),
    h_cummean = .window_cum(x, gid, "mean", ctx$grouped))
}
# A per-group summary, broadcast back to every row of its group.
.ctx_summary <- function(e, ctx, env, bindings) {
  a <- .agg_parse(e, env)
  f <- ctx$frame
  if (!nrow(f)) return(.const(NA_real_, 0))
  pos <- .tmp(f, ".hp_position"); value <- .tmp(f, ".hp_value", pos)
  g <- f[, ctx$gid]
  g[[pos]] <- .row_sequence(nrow(f))
  if (a$fn != "nrow") {
    g[[value]] <- if (is.character(a$arg)) f[[.cols_exist(f, a$arg)]]
                  else .column(.ctx_eval(a$arg, ctx, env, bindings), f)
    a$col <- value
  }
  out <- .tmp(g, ".hp_summary")
  summary <- .aggregate(g, ctx$gid, list(a[c("fn", "col", "na")]), out)
  merged <- h2o::h2o.merge(g[, c(ctx$gid, pos)], summary, by = ctx$gid, all.x = TRUE)
  .sort(merged, pos)[[out]]
}
# Mutation specifications: named expressions and expanded h_across() calls.
.mutate_specs <- function(dots, f, env) {
  out <- list()
  for (i in seq_along(dots)) {
    e <- dots[[i]]
    if (.call_name(e) == "h_across") {
      out <- c(out, .across_exprs(e, f, env))
    } else {
      nm <- names(dots)[i]
      if (is.null(nm) || is.na(nm) || !nzchar(nm)) stop("Mutation expressions must be named.")
      out[[length(out) + 1L]] <- list(name = nm, expr = e, env = env)
    }
  }
  out
}
.context_mutate <- function(.data, specs, groups) {
  names_out <- vapply(specs, `[[`, character(1), "name")
  ctx <- .window_context(.data$frame, groups, reserved = names_out)
  for (s in specs) {
    value <- .ctx_eval(s$expr, ctx, s$env)
    if (is.null(value)) {
      ctx$original <- setdiff(ctx$original, s$name)
    } else {
      ctx$frame[[s$name]] <- .column(value, ctx$frame)
      ctx$original <- union(ctx$original, s$name)
    }
  }
  .data$frame <- .finish_context(ctx)
  .data
}
# Keep the rows where every condition is TRUE (h_filter) or drop the rows
# where every condition is TRUE (h_filter_out). Missing conditions count as FALSE.
.filter_mask <- function(masks, out) {
  masks <- lapply(masks, function(m) h2o::h2o.ifelse(is.na(m), 0, m))
  mask <- Reduce(`&`, masks)
  if (out) !mask else mask
}
.context_filter <- function(f, exprs, groups, env, out) {
  ctx <- .window_context(f, groups)
  masks <- lapply(exprs, function(e) .column(.ctx_eval(e, ctx, env), ctx$frame))
  ctx$frame <- ctx$frame[.filter_mask(masks, out), ]
  .finish_context(ctx)
}

h_roll_mean <- function(x, k = 3, partial = TRUE, na.rm = FALSE) {
  x <- .window_numeric(x)
  .window_roll(x, .const(1, nrow(x)), k, partial, na.rm)
}
.rank_helper <- function(e, env, method) {
  down <- .call_name(e) == "desc"
  if (down && length(e) != 2L) stop("desc() requires one column.")
  # The argument is an H2O column expression, evaluated like a normal argument.
  x <- .window_numeric(eval(if (down) e[[2L]] else e, env))
  .window_rank(x, .const(1, nrow(x)), down, method)
}
h_min_rank <- function(x) .rank_helper(substitute(x), parent.frame(), "min")
h_dense_rank <- function(x) .rank_helper(substitute(x), parent.frame(), "dense")
h_percent_rank <- function(x) .rank_helper(substitute(x), parent.frame(), "percent")
h_cume_dist <- function(x) .rank_helper(substitute(x), parent.frame(), "cume")
h_row_number <- function() {
  stop("h_row_number() must be used inside h_mutate(), h_filter() or h_summarize().")
}
