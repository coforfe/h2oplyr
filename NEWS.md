# h2oplyr 1.0.0

## New features

- `h_mutate()` evaluates general expressions within groups (`h_group_by()` or
  `.by`). Window helpers, cumulative helpers and the reductions `mean()`,
  `sum()`, `min()`, `max()`, `sd()`, `var()`, `median()`, `n()` and
  `n_distinct()` can be combined in ordinary expressions, for example
  `body_mass_g - mean(body_mass_g, na.rm = TRUE)` or `x - h_lag(x)`. A
  reduction is repeated on every row of its group; without groups it uses the
  whole table. Window helpers accept expressions, not only column names.
- `h_filter()` and `h_filter_out()` gain `.by` and accept the same window and
  reduction calls, for example `h_filter(p, body_mass_g > mean(body_mass_g,
  na.rm = TRUE), .by = species)`.
- `h_summarize()` accepts expressions inside a reduction (`mean(x * 2)`) and
  expressions that combine reductions (`max(x) - min(x)`, `sd(x) / mean(x)`).
- Grouped slices: `h_slice_head()`, `h_slice_tail()`, `h_slice_min()`,
  `h_slice_max()` and `h_slice_sample()` (without replacement) respect
  `h_group_by()` and gain a per-call `by` argument.
- Grouped `h_cumsum()`, `h_cummax()` and `h_cummin()`, and the new
  `h_cummean()`. Each group restarts, and a missing value only affects the rest
  of its own group.
- New ranking helpers `h_dense_rank()`, `h_percent_rank()` and `h_cume_dist()`,
  grouped or ungrouped, with `desc()` support.
- `h_fill()` respects groups and gains `.by` and the directions `"downup"` and
  `"updown"`.
- `h_transmute()` accepts grouped input and keeps the grouping columns.
- New verbs `h_add_count()`, `h_pull()` and `h_rename_with()`.
- `h_across()` accepts arguments by name and the `{.col}`/`{.fn}` name tokens
  used by dplyr; its functions may refer to other columns and run within groups.
- `h_glimpse()` lists one aligned line per column, and its `width` argument
  (now `getOption("width")` by default) is used.

## Bug fixes

- Window helpers and `h_fill()` applied to categorical columns returned integer
  codes instead of labels in grouped mutations and fills. Labels are now kept.
- `h_if_else()`, `h_case_when()`, `h_coalesce()` and `h_na_if()` returned codes
  when the result combined categorical columns. Labels are now kept.
- Selection helpers (`starts_with()`, `where()`, ...) failed inside h2oplyr
  verbs when dplyr or tidyselect was attached after h2oplyr. h2oplyr now always
  uses its own helpers.
- The synthetic `windows.csv` fixture is read with column-wise missing-value
  strings, so its missing group keys are tested as true missing values.

## Breaking changes

- `h_filter_out()` keeps rows whose condition is missing, as
  `dplyr::filter_out()` does. Previously those rows were dropped.
- `h_filter()` rejects named conditions (`h_filter(x, y = 3)`), a common typo for
  `==` that previously kept every row.
- Grouped `h_mutate()` no longer rejects row-wise expressions or cumulative
  helpers, and window inputs no longer need to be bare column names.

## Documentation

- The vignette is rewritten in three tabs: how to use h2oplyr, from the first
  steps to grouped windows; a translation from dplyr whose results are checked
  against dplyr when it is installed (`dplyr` and `tidyr` are now suggested);
  and a "What's new in 1.0.0" tab with the new features, fixes and behaviour
  changes of this release. Sections that use new features are labelled.
- Help pages describe the new grouped semantics; every export has an asserted
  example (83 exports).
- The README is a short tour of the guide, with results computed by H2O.
- `URL` and `BugReports` point to the package website and GitHub repository.

# h2oplyr 0.3.0

- Support grouped h_mutate() with h_group_by() or per-call .by for direct
  h_lag(), h_lead(), h_roll_mean(), h_min_rank() and h_row_number() calls.
- Preserve input row order, isolate each group, and support multiple grouping
  keys and missing keys. Keep existing groups; .by grouping is temporary.
- Add right-aligned h_roll_mean() with explicit partial-window and NA policies,
  numeric h_min_rank() with minimum ranks for ties and desc() support, and
  the zero-argument mutation helper h_row_number().
- Reject unsupported grouped expressions and overwriting grouping keys.
  Grouped cumulative operations, grouped across/transmute, and optimized
  large-window algorithms are not part of this release.
- Add independent synthetic reference cases, boundary regressions, examples
  for all 76 exports, and an English vignette section with visible grouped
  window results and an executable transaction-shaped workflow.
- Keep all row transformations on H2O, without new runtime dependencies.

# h2oplyr 0.2.6

- Remove the internal numeric seed assignment from h_slice_sample(). With
  seed = NULL, call h2o.runif() without a seed argument; only forward seeds
  explicitly supplied by the caller, with or without replacement.
- Document optional seeds and test unseeded sampling and explicit-seed
  reproducibility in both sampling modes.

# h2oplyr 0.2.5

- Display a period after section numbers in vignette headings and contents.

# h2oplyr 0.2.4

- Add “à la dplyr” to the vignette title and index entry.
- Separate and highlight the workflow in its own colored box.
- Use the same blue styling for all eight Takeaway boxes.

# h2oplyr 0.2.3

- Add bounded H2O value previews and explicit, visible tutorial assertions.
- Improve vignette typography, tables, navigation and explanatory callouts
  with embedded CSS, without new runtime dependencies or external assets.
- Document scalar retrieval for display and distinguish server-free rebuilds.

# h2oplyr 0.2.2

- Render the species summary in the English vignette as a single formatted
  table, without interleaving Markdown output with the printing code.
- Preserve the H2O calculations and all package functions unchanged.

# h2oplyr 0.2.1

- Remove namespace instrumentation from distributed tests to comply with CRAN
  policy. Integration tests now compare H2O function bindings without mutation.
- Preserve all 73 asserted examples and semantic regression tests.
- Keep runtime download interception in separate maintainer tools that are not
  included in the source package.

# h2oplyr 0.2.0

* First modular R package release, replacing the standalone prototype.
* H2O is the only non-base runtime dependency; no local table fallback.
* Closed remote expression interpreter and metadata-based selectors.
* Remote summaries, including median and n_distinct; .by and .add support.
* Remote full joins, relationship validation, semi and anti joins.
* Correct missing comparisons, multiple sort keys, ties and zero-row slices.
* Remote exact-size sampling, including replacement; remote lag and lead.
* Remote text concatenation, reshaping and missing-value filling.
* Intentional migration changes: h2o_tbl requires H2OFrame; h_collect returns
  H2OFrame; h_nest_by returns remote keys and a list of remote handles.
* Unsupported grouped operations and arbitrary R callbacks fail explicitly.
* Every export has an asserted example; English penguins vignette and tests.
