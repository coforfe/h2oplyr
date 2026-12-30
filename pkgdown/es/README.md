# h2oplyr <img src="https://raw.githubusercontent.com/coforfe/h2oplyr/main/man/figures/logo.png" align="right" height="190" alt="Logo de h2oplyr" />

<!-- badges: start -->
[![CRAN status](https://www.r-pkg.org/badges/version/h2oplyr)](https://CRAN.R-project.org/package=h2oplyr)
[![R-CMD-check](https://github.com/coforfe/h2oplyr/actions/workflows/R-CMD-check.yaml/badge.svg)](https://github.com/coforfe/h2oplyr/actions/workflows/R-CMD-check.yaml)
[![Licencia: MIT](https://img.shields.io/badge/licencia-MIT-1d6f9a.svg)](https://github.com/coforfe/h2oplyr/blob/main/LICENSE)
<!-- badges: end -->

**La gramática de dplyr, ejecutada en H2O.** h2oplyr lleva los verbos de dplyr a
los datos que residen en un clúster de [H2O](https://h2o.ai/): las filas se
quedan en H2O, todas las transformaciones se ejecutan allí y R solo envía las
instrucciones.

- **Conocido.** Los verbos de siempre, con el prefijo `h_` y la tubería nativa.
- **Remoto.** Ningún verbo descarga filas para transformarlas.
- **Comprobado.** La guía ejecuta las mismas secuencias con dplyr y compara los resultados celda a celda.
- **Ligero.** `h2o` es la única dependencia en ejecución, aparte de R base.

<br clear="right" />

<p align="center">
<img src="https://raw.githubusercontent.com/coforfe/h2oplyr/main/man/figures/how-it-works.svg" width="100%" alt="R envía instrucciones al clúster de H2O, donde se quedan las filas; solo vuelven las que se piden" />
</p>

**[Leer la guía](https://coforfe.github.io/h2oplyr/es/articles/h2oplyr-penguins.html)** · [English version](https://coforfe.github.io/h2oplyr/)

## Instalación

```r
# Versión 1.0.0, desde GitHub
# install.packages("remotes")
remotes::install_github("coforfe/h2oplyr")

# Última versión en CRAN
install.packages("h2oplyr")
```

También necesita Java y un clúster de H2O cuya versión coincida con la del
paquete `h2o` de R. h2oplyr nunca inicia ni detiene un clúster.

## Un recorrido rápido

Inicie un clúster y cargue los pingüinos de Palmer incluidos en el paquete. Para
sus propios datos, envuelva cualquier `H2OFrame` con `h2o_tbl()`.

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

Un `h2o_tbl` es una pequeña referencia: al imprimirlo se ve su forma, no sus
filas. Las tablas siguientes muestran las primeras filas de cada resultado.

### Resumir por grupos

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

### Comparar cada fila con su grupo

Las medias de grupo, los rangos, los retardos y los acumulados se combinan con la
aritmética habitual. Aquí, las aves inusualmente pesadas *para su especie y sexo*:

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

### Recortar dentro de los grupos

``` r
heaviest <- h_slice_max(penguins, body_mass_g, n = 1, by = island)
```

|  island   |  species  | sex  | body_mass_g |
|:---------:|:---------:|:----:|:-----------:|
|  Biscoe   |  Gentoo   | male |    6300     |
|   Dream   | Chinstrap | male |    4800     |
| Torgersen |  Adelie   | male |    4700     |

### Unir y reestructurar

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

## Viniendo de dplyr

Casi toda la traducción consiste en añadir `h_`:

| Tarea | dplyr / tidyr | h2oplyr |
|:--|:--|:--|
| Columnas | `select()`, `rename()`, `rename_with()`, `relocate()`, `pull()` | `h_select()`, `h_rename()`, `h_rename_with()`, `h_relocate()`, `h_pull()` |
| Filas | `filter()`, `filter_out()`, `arrange()`, `distinct()`, `slice_*()` | `h_filter()`, `h_filter_out()`, `h_arrange()`, `h_distinct()`, `h_slice_*()` |
| Columnas nuevas | `mutate()`, `across()`, `if_else()`, `case_when()` | `h_mutate()`, `h_across()`, `h_if_else()`, `h_case_when()` |
| Grupos | `group_by()`, `.by`, `summarise()`, `count()`, `add_count()` | `h_group_by()`, `.by`, `h_summarize()`, `h_count()`, `h_add_count()` |
| Ventanas | `lag()`, `lead()`, `min_rank()`, `cumsum()`, ... | `h_lag()`, `h_lead()`, `h_min_rank()`, `h_cumsum()`, ... |
| Uniones | `left_join()`, `semi_join()`, `anti_join()`, ... | `h_left_join()`, `h_semi_join()`, `h_anti_join()`, ... |
| Reestructurar | `pivot_longer()`, `pivot_wider()`, `separate()`, `unite()` | `h_pivot_longer()`, `h_pivot_wider()`, `h_separate()`, `h_unite()` |
| Valores ausentes | `drop_na()`, `replace_na()`, `fill()`, `coalesce()` | `h_drop_na()`, `h_replace_na()`, `h_fill()`, `h_coalesce()` |

Puede cargar los dos paquetes en la misma sesión.

## Novedades de la 1.0.0

- **Cualquier cálculo dentro de los grupos.** Medias, recuentos, ventanas y
  acumulados se combinan libremente en `h_mutate()`, `h_filter()` y `h_summarize()`.
- **Recortes, rellenos y acumulados por grupo**, con `by`, `.by` o `h_group_by()`.
- **Siete funciones nuevas:** `h_add_count()`, `h_pull()`, `h_rename_with()`,
  `h_cummean()`, `h_dense_rank()`, `h_percent_rank()` y `h_cume_dist()`.
- **Correcciones.** Las columnas categóricas conservan sus etiquetas en retardos,
  rellenos y elecciones condicionales.
- **Cambio de comportamiento.** `h_filter_out()` conserva ahora las filas cuya
  condición es `NA`, como hace dplyr.

La lista completa está en [NEWS](https://github.com/coforfe/h2oplyr/blob/main/NEWS.md) (en inglés).

## Conviene saber

- **Las expresiones se traducen, no se ejecutan en R.** Se admiten la aritmética,
  las comparaciones, las funciones matemáticas y de texto habituales, las
  auxiliares del paquete y `mean`, `sum`, `min`, `max`, `sd`, `var`, `median`,
  `n()` y `n_distinct()`. Cualquier otra función se detiene con un error; nunca se
  aplica a datos descargados.
- **El orden es explícito.** H2O no conserva el orden de las filas tras uniones o
  resúmenes: use `h_arrange()` antes de ventanas como `h_lag()`.
- **Para traer a R un resultado pequeño**, pídalo: `as.data.frame(as_h2o(x))`.

## Más información

- **[Guía completa en español](https://coforfe.github.io/h2oplyr/es/articles/h2oplyr-penguins.html)**: un caso
  completo, la comparación con dplyr, las novedades y ejercicios. En R está en
  inglés: `vignette("h2oplyr-penguins")`.
- [Referencia de funciones](https://coforfe.github.io/h2oplyr/es/reference/index.html) (en inglés).
- Dudas y errores: [abra una incidencia](https://github.com/coforfe/h2oplyr/issues).

---

MIT © Carlos Ortega. Datos de los pingüinos de Palmer: Horst, Hill y Gorman (2020), CC0.
h2oplyr es un paquete independiente, sin relación con H2O.ai.
