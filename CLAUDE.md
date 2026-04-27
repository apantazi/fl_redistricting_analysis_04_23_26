# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project intent

This directory is a data-only bundle (exported from Dave's Redistricting App) that will host R Markdown analyses of Florida's U.S. House map. The newsroom angle: Gov. DeSantis wants to redistrict Florida mid-decade to add ~5 GOP seats. The analyses here should show (a) how much existing districts have swung election-to-election — framing aggressive new gerrymanders as potentially brittle if voters swing back — and (b) what the six example maximalist plans would look like on the same election data.

Six example maximalist redistricting plans (`Florida_1.csv` … `Florida_6.csv`) are provided alongside the enacted 2022 map (`FL_2022_Congressional.csv`). Analyses should treat the six `Florida_*.csv` files as alternative plans to compare against the enacted map.

The file origins (with links) can be found in `fl_plan.csv` where you can then download and export the shapefiles.

## Data model (per README.txt)

Each CSV is one row per district (28 FL congressional districts + header). Column naming:

```
<category>_<year>_<dataset>[_<modifier>]_<field>
```

- **Categories**: `T` (Total Pop), `V` (Voting-Age Pop), `E` (Election), `X` (Custom dataset)
- **Election datasets in these files**: `PRES`, `SEN`, `GOV`, `AG`, `TREAS`, `CONG`, and the DRA `COMP` composite (`E_16-20_COMP`, `E_16-22_COMP`, `E_20-24_COMP`)
- **Election fields**: `Total`, `Dem`, `Rep` (third-party share = `Total - Dem - Rep`)
- **Compactness columns** (end of each CSV): `Reock`, `Polsby-Popper`, `KIWYSI Score` (higher = less compact for KIWYSI)
- **Demographic modifiers**: `NH` = non-Hispanic, `ACS` = 5-year ACS, `CENS` = decennial, `CVAP` = citizen VAP

### Gotchas specific to this export

- **No `Label` column.** README.txt says "the first two columns are ID and Label" but these exports only have `ID`. Do **not** `select(ID, Label, ...)` — it will fail. Build district labels as `paste0("FL-", ID)` or by joining incumbent data on `ID`.
- **`Florida_*.csv` has extra columns `FL_2022_Congressional.csv` lacks**: `X_24_President_2024_R`, `X_24_President_2024_D`, `X_24_President_2024_Tot` (custom DRA dataset). These duplicate `E_24_PRES_*` with swapped R/D column positions — prefer `E_24_PRES_*` for consistency across maps.
- Some composite/modifier columns are all zeros in certain rows (e.g. some `V_20_VAP_NH_*` fields). Handle division-by-zero before computing rates.
- Files load cleanly with `readr::read_csv(..., show_col_types = FALSE)`.

## Elections available for the D-vs-R win tally

Every map CSV contains these partisan, two-party contests. When counting "elections won by R vs D in each district," include all of them (the user specifically asked for all elections in the CSVs):

- 2008, 2012, 2016, 2020, 2024 President
- 2016, 2022, 2024 U.S. Senate
- 2018 Senate, Governor, Attorney General, Treasurer
- 2022 Senate, Governor, Attorney General, Treasurer, U.S. Congress
- Composites: `E_16-20_COMP`, `E_16-22_COMP`, `E_20-24_COMP` (DRA-blended — usually report separately from real races)

Swing = margin in election B minus margin in election A, where `margin = (Dem - Rep) / Total`. The user is especially interested in large election-to-election swings as evidence that aggressive new lines could revert.

## Reference analysis (sibling directory)

`../redistricting_analysis_04_22_26/analysis.R` is a tidyverse script the user wrote for a separate 7-state redistricting piece. **Reuse patterns, not code verbatim** — it assumes a `Label` column and a filename convention like `{STATE}_{YEAR}_{plan_type}.csv` that does not match this directory. Useful bits to lift:

- Margin / rating bucketing (`<2%` Toss-up, `<5%` Lean, `<10%` Likely, else Safe)
- Flip direction logic (`R→D`, `D→R`, No flip)
- **Incumbent join** — pulls `https://unitedstates.github.io/congress-legislators/legislators-current.csv`, filters `type == "rep"`, joins on `(state, ID = as.numeric(district))`. This is how to attach the current FL delegation to any map (enacted or proposed) and flag incumbents sitting in districts that a proposed plan would draw against their party.

## Working conventions

- **R environment**: code is expected to run as R Markdown (`.Rmd`) notebooks using tidyverse (`dplyr`, `tidyr`, `readr`, `purrr`, `ggplot2`, `stringr`, `redistmetrics`). The sibling script's style is idiomatic — follow it (`|>` pipe, lambda shorthand `\(x)`, `map_dfr`).
- **Reading all six plans + enacted**: glob the directory and key on filename (`FL_2022_Congressional` → enacted; `Florida_[1-6]` → proposed plans 1–6), adding a `plan` column before binding.
- **Loading all seven maps together**: the enacted CSV has fewer columns than the proposed plans (missing the `X_24_*` triplet). Use `dplyr::bind_rows` (fills with `NA`) or pre-select the common columns before binding.

## Visual / editorial rules (from user + included PDFs)

These PDFs are style references for the newsroom the work is being prepared for — **Axios**. Follow them when producing charts:
- `Axios Visuals Handbook.pdf`, `General style guide.pdf`, `Data Viz language style guide.pdf`
- `Datawrapper styles & code.pdf`, `Datawrapper image sizes.pdf`
- `Chart editing checklist!.pdf`, `How we make data viz.pdf`

**Non-negotiable from the user**: all charts must be **descriptive, not declarative**. Chart titles describe what the reader is looking at ("Florida's 22nd district election swing from 2020 and 2024") rather than argue a conclusion ("Florida's map is risky for Republicans"). Apply this to titles.

## Commands

There is no build/test harness — this is a data + notebooks project. Typical operations:

- Render an analysis notebook: `Rscript -e "rmarkdown::render('<file>.Rmd')"`
- Run the sibling reference script for comparison: `Rscript ../redistricting_analysis_04_22_26/analysis.R` (note: it `list.files("./")` from its own directory)
- Quick inspection: `Rscript -e "readr::read_csv('FL_2022_Congressional.csv', show_col_types=FALSE) |> dplyr::glimpse()"`
