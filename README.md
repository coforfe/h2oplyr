<!-- README.md is generated from README.Rmd: edit this file and run, with an H2O cluster on PORT,
     H2OPLYR_VIGNETTE_PORT=PORT Rscript -e 'knitr::knit("README.Rmd")' -->

# h2oplyr <img src="man/figures/logo.png" align="right" height="190" alt="h2oplyr logo" />

<!-- badges: start -->
[![CRAN status](https://www.r-pkg.org/badges/version/h2oplyr)](https://CRAN.R-project.org/package=h2oplyr)
[![R-CMD-check](https://github.com/coforfe/h2oplyr/actions/workflows/R-CMD-check.yaml/badge.svg)](https://github.com/coforfe/h2oplyr/actions/workflows/R-CMD-check.yaml)
[![License: MIT](https://img.shields.io/badge/license-MIT-1d6f9a.svg)](https://github.com/coforfe/h2oplyr/blob/main/LICENSE)
<!-- badges: end -->

**The dplyr grammar, running in H2O.** h2oplyr brings dplyr-style verbs to data that
live in an [H2O](https://h2o.ai/) cluster: the rows stay in H2O, every
transformation runs there, and R only sends the instructions.

- **Familiar.** The verbs you know, with an `h_` prefix and the native pipe.
- **Remote.** No verb downloads rows to transform them.
- **Checked.** The guide runs the same pipelines with dplyr and compares the results cell by cell.
- **Light.** `h2o` is the only non-base runtime dependency.

<br clear="right" />

<p align="center">
<img src="man/figures/how-it-works.svg" width="100%" alt="R sends instructions to the H2O cluster, where the rows stay; only the rows you ask to see come back" />
</p>

**[Read the guide](https://coforfe.github.io/h2oplyr/articles/h2oplyr-penguins.html)** · [Install](#install) · [Quick tour](#quick-tour) · [Coming from dplyr](#coming-from-dplyr) · [What's new](#whats-new-in-100) · [Limits](#good-to-know) · [Learn more](#learn-more)

## Install

```r
# Version 1.0.0, from GitHub
# install.packages("remotes")
remotes::install_github("coforfe/h2oplyr")

# Latest CRAN release
install.packages("h2oplyr")
```

You also need Java and an H2O cluster whose version matches your `h2o` R
package. h2oplyr never starts or stops a cluster for you.

## Quick tour

Start a cluster and load the Palmer penguins included in the package. For your
own data, wrap any `H2OFrame` with `h2o_tbl()`.

```r
library(h2oplyr)
h2o::h2o.init(nthreads = 2, max_mem_size = "2G")
```

``` r
penguins <- h_penguins()
penguins
#> <h2o_tbl> 344 rows x 8 columns; remote H2O frame
#> Columns: species, island, bill_length_mm, bill_depth_mm, flipper_length_mm, body_mass_g, sex, year
```

An `h2o_tbl` is a small handle: printing it shows its shape, not its rows. The
tables below show the first rows of each result.

### Summarise by group

``` r
by_species <- penguins |>
  h_summarize(n      = n(),
              mass   = mean(body_mass_g, na.rm = TRUE),
              spread = max(body_mass_g, na.rm = TRUE) - min(body_mass_g, na.rm = TRUE),
              .by = species) |>
  h_arrange(desc(mass))
```

|  species  |  n  |  mass   | spread |
|:---------:|:---:|:-------:|:------:|
|  Gentoo   | 124 | 5076.02 |  2350  |
| Chinstrap | 68  | 3733.09 |  2100  |
|  Adelie   | 152 | 3700.66 |  1925  |

### Compare each row with its group

Group means, ranks, lags and running totals can be mixed with ordinary
arithmetic. Here, the birds that are unusually heavy *for their species and sex*:

``` r
unusual <- penguins |>
  h_drop_na(body_mass_g, sex) |>
  h_mutate(z    = (body_mass_g - mean(body_mass_g)) / sd(body_mass_g),
           rank = h_min_rank(desc(body_mass_g)),
           .by = c(species, sex)) |>
  h_filter(z > 2) |>
  h_arrange(desc(z))
```

|  species  |  sex   | island | body_mass_g |  z   | rank |
|:---------:|:------:|:------:|:-----------:|:----:|:----:|
|  Gentoo   |  male  | Biscoe |    6300     | 2.60 |  1   |
| Chinstrap |  male  | Dream  |    4800     | 2.38 |  1   |
| Chinstrap | female | Dream  |    4150     | 2.18 |  1   |
|  Adelie   |  male  | Biscoe |    4775     | 2.11 |  1   |

### Slice within groups

``` r
heaviest <- h_slice_max(penguins, body_mass_g, n = 1, by = island)
```

|  island   |  species  | sex  | body_mass_g |
|:---------:|:---------:|:----:|:-----------:|
|  Biscoe   |  Gentoo   | male |    6300     |
|   Dream   | Chinstrap | male |    4800     |
| Torgersen |  Adelie   | male |    4700     |

### Join and reshape

``` r
bills <- penguins |>
  h_summarize(length = mean(bill_length_mm, na.rm = TRUE),
              depth  = mean(bill_depth_mm, na.rm = TRUE), .by = species) |>
  h_pivot_longer(c(length, depth), names_to = "bill", values_to = "mm") |>
  h_arrange(species, desc(mm))
```

|  species  |  bill  |  mm   |
|:---------:|:------:|:-----:|
|  Adelie   | length | 38.79 |
|  Adelie   | depth  | 18.35 |
| Chinstrap | length | 48.83 |
| Chinstrap | depth  | 18.42 |
|  Gentoo   | length | 47.50 |
|  Gentoo   | depth  | 14.98 |

## Coming from dplyr

Most of the translation is adding `h_`:

| Task | dplyr / tidyr | h2oplyr |
|:--|:--|:--|
| Columns | `select()`, `rename()`, `rename_with()`, `relocate()`, `pull()` | `h_select()`, `h_rename()`, `h_rename_with()`, `h_relocate()`, `h_pull()` |
| Rows | `filter()`, `filter_out()`, `arrange()`, `distinct()`, `slice_*()` | `h_filter()`, `h_filter_out()`, `h_arrange()`, `h_distinct()`, `h_slice_*()` |
| New columns | `mutate()`, `across()`, `if_else()`, `case_when()` | `h_mutate()`, `h_across()`, `h_if_else()`, `h_case_when()` |
| Groups | `group_by()`, `.by`, `summarise()`, `count()`, `add_count()` | `h_group_by()`, `.by`, `h_summarize()`, `h_count()`, `h_add_count()` |
| Windows | `lag()`, `lead()`, `min_rank()`, `cumsum()`, ... | `h_lag()`, `h_lead()`, `h_min_rank()`, `h_cumsum()`, ... |
| Joins | `left_join()`, `semi_join()`, `anti_join()`, ... | `h_left_join()`, `h_semi_join()`, `h_anti_join()`, ... |
| Reshape | `pivot_longer()`, `pivot_wider()`, `separate()`, `unite()` | `h_pivot_longer()`, `h_pivot_wider()`, `h_separate()`, `h_unite()` |
| Missing values | `drop_na()`, `replace_na()`, `fill()`, `coalesce()` | `h_drop_na()`, `h_replace_na()`, `h_fill()`, `h_coalesce()` |

You can load both packages in the same session.

## What's new in 1.0.0

- **Any calculation within groups.** Means, counts, windows and running totals
  combine freely inside `h_mutate()`, `h_filter()` and `h_summarize()`.
- **Grouped slices, fills and running totals**, with `by`, `.by` or `h_group_by()`.
- **Seven new functions:** `h_add_count()`, `h_pull()`, `h_rename_with()`,
  `h_cummean()`, `h_dense_rank()`, `h_percent_rank()` and `h_cume_dist()`.
- **Fixes.** Categorical columns keep their labels in lags, fills and conditional choices.
- **Behaviour change.** `h_filter_out()` now keeps rows whose condition is
  `NA`, as dplyr does.

The complete list is in [NEWS](https://github.com/coforfe/h2oplyr/blob/main/NEWS.md).

## Good to know

- **Expressions are translated, not run in R.** Arithmetic, comparisons, common
  maths and text functions, the package helpers and `mean`, `sum`, `min`, `max`,
  `sd`, `var`, `median`, `n()` and `n_distinct()` are supported. Any other
  function stops with an error; it never runs on downloaded data.
- **Order is explicit.** H2O does not keep row order after joins or summaries:
  use `h_arrange()` before windows such as `h_lag()`.
- **To bring a small result to R**, ask for it: `as.data.frame(as_h2o(x))`.

## Learn more

- **[Read the full guide](https://coforfe.github.io/h2oplyr/articles/h2oplyr-penguins.html)**: a complete case,
  the comparison with dplyr, what is new and exercises. In R:
  `vignette("h2oplyr-penguins")`.
- [Function reference](https://coforfe.github.io/h2oplyr/reference/index.html).
- [Web y guía en español](https://coforfe.github.io/h2oplyr/es/).
- Questions and bugs: [open an issue](https://github.com/coforfe/h2oplyr/issues).

---

MIT © Carlos Ortega. Palmer penguins data: Horst, Hill and Gorman (2020), CC0;
see [provenance](https://github.com/coforfe/h2oplyr/blob/main/inst/extdata/PROVENANCE.md).
h2oplyr is an independent package, not affiliated with H2O.ai.
