# Shared setup for Florida redistricting analyses.
# Sourced at the top of every .Rmd in this directory.

suppressPackageStartupMessages({
  library(dplyr)
  library(tidyr)
  library(readr)
  library(purrr)
  library(stringr)
  library(ggplot2)
  library(scales)
  library(forcats)
  library(knitr)
})

PARTY_COLORS <- c(D = "#1F5AA6", R = "#CE2029", Tie = "#888888", Other = "#888888")

# Axios-ish ggplot theme: light background, horizontal-only gridlines,
# serif-ish title weight via bold, descriptive (not declarative) left-aligned titles.
theme_fl <- function(base_size = 12) {
  theme_minimal(base_size = base_size, base_family = "sans") +
    theme(
      plot.title.position = "plot",
      plot.caption.position = "plot",
      plot.title = element_text(face = "bold", size = rel(1.05), margin = margin(b = 4)),
      plot.subtitle = element_text(color = "#444444", size = rel(0.9), margin = margin(b = 10)),
      plot.caption = element_text(color = "#777777", size = rel(0.75), hjust = 0,
                                  margin = margin(t = 10)),
      panel.grid.minor = element_blank(),
      panel.grid.major.x = element_blank(),
      panel.grid.major.y = element_line(color = "#E5E5E5", linewidth = 0.3),
      axis.ticks = element_blank(),
      axis.title = element_text(size = rel(0.85), color = "#444444"),
      strip.text = element_text(face = "bold", size = rel(0.9), hjust = 0),
      legend.position = "top",
      legend.title = element_text(size = rel(0.85))
    )
}

# ---- data loading ---------------------------------------------------------

# Resolve where the CSVs live. Rmds are knit from this directory; fall back
# to `.` if someone sources this script from elsewhere.
DATA_DIR <- if (file.exists("FL_2022_Congressional.csv")) "." else {
  tryCatch(
    if (requireNamespace("rprojroot", quietly = TRUE))
      rprojroot::find_root(rprojroot::has_file("FL_2022_Congressional.csv"))
    else ".",
    error = function(e) "."
  )
}

PLAN_FILES <- tibble::tribble(
  ~plan,               ~file,                         ~is_enacted,
  "Enacted 2022",      "FL_2022_Congressional.csv",   TRUE,
  "FL Gov 2026 Submission",           "FL_Gov_2026_submission.csv",                 FALSE
)

load_plan <- function(file, plan_label, is_enacted) {
  path <- file.path(DATA_DIR, file)
  read_csv(path, show_col_types = FALSE) |>
    mutate(plan = plan_label, is_enacted = is_enacted, .before = 1)
}

load_all_plans <- function() {
  pmap_dfr(PLAN_FILES, \(plan, file, is_enacted) load_plan(file, plan, is_enacted))
}

# ---- election column parsing ---------------------------------------------

# Real (non-composite) partisan contests with a two-party Dem/Rep split
# present in every plan CSV.
ELECTIONS <- tibble::tribble(
  ~code,          ~year, ~race,        ~race_label,
  "E_08_PRES",    2008,  "PRES",       "2008 President",
  "E_12_PRES",    2012,  "PRES",       "2012 President",
  "E_16_PRES",    2016,  "PRES",       "2016 President",
  "E_16_SEN",     2016,  "SEN",        "2016 Senate",
  "E_18_SEN",     2018,  "SEN",        "2018 Senate",
  "E_18_GOV",     2018,  "GOV",        "2018 Governor",
  "E_18_AG",      2018,  "AG",         "2018 Attorney General",
  "E_18_TREAS",   2018,  "TREAS",      "2018 CFO/Treasurer",
  "E_20_PRES",    2020,  "PRES",       "2020 President",
  "E_22_SEN",     2022,  "SEN",        "2022 Senate",
  "E_22_GOV",     2022,  "GOV",        "2022 Governor",
  "E_22_AG",      2022,  "AG",         "2022 Attorney General",
  "E_22_TREAS",   2022,  "TREAS",      "2022 CFO/Treasurer",
  "E_22_CONG",    2022,  "CONG",       "2022 U.S. House",
  "E_24_PRES",    2024,  "PRES",       "2024 President",
  "E_24_SEN",     2024,  "SEN",        "2024 Senate"
)

# Pivot wide CSV into long (plan × district × election) with margin.
# margin = (Dem - Rep) / Total ; positive = Dem win, negative = Rep win.
long_elections <- function(wide_df) {
  elec_codes <- ELECTIONS$code
  needed <- c(
    paste0(elec_codes, "_Total"),
    paste0(elec_codes, "_Dem"),
    paste0(elec_codes, "_Rep")
  )
  # Some columns may be absent on a given plan; keep only those that exist.
  present <- intersect(needed, names(wide_df))

  wide_df |>
    select(plan, is_enacted, ID, all_of(present)) |>
    pivot_longer(
      cols = -c(plan, is_enacted, ID),
      names_to = c("code", "field"),
      names_pattern = "(E_[0-9]+_[A-Z]+)_(Total|Dem|Rep)"
    ) |>
    pivot_wider(names_from = field, values_from = value) |>
    left_join(ELECTIONS, by = "code") |>
    mutate(
      margin = if_else(Total > 0, (Dem - Rep) / Total, NA_real_),
      winner = case_when(
        is.na(margin)   ~ NA_character_,
        margin >  0.0005 ~ "D",
        margin < -0.0005 ~ "R",
        TRUE            ~ "Tie"
      )
    ) |>
    arrange(plan, ID, year)
}

# Standard Cook-style rating based on |margin|.
rate_margin <- function(m) {
  party <- if_else(m > 0, "D", "R")
  case_when(
    is.na(m)          ~ NA_character_,
    abs(m) < 0.02     ~ "Toss-up",
    abs(m) < 0.05     ~ paste("Lean", party),
    abs(m) < 0.10     ~ paste("Likely", party),
    TRUE              ~ paste("Safe", party)
  )
}

rating_levels <- c("Safe R", "Likely R", "Lean R", "Toss-up",
                   "Lean D", "Likely D", "Safe D")

# ---- legislators (enacted map only) --------------------------------------

# Pulls the current U.S. House roster for Florida. Cached locally so repeated
# knits don't re-download. Returns NULL if offline.
load_fl_reps <- function(cache = file.path(DATA_DIR, ".legislators_cache.csv")) {
  if (file.exists(cache) &&
      difftime(Sys.time(), file.info(cache)$mtime, units = "days") < 14) {
    return(read_csv(cache, show_col_types = FALSE))
  }
  res <- tryCatch(
    read_csv("https://unitedstates.github.io/congress-legislators/legislators-current.csv",
             show_col_types = FALSE),
    error = function(e) NULL
  )
  if (is.null(res)) return(NULL)
  fl <- res |>
    filter(type == "rep", state == "FL") |>
    transmute(
      ID = as.integer(district),
      incumbent = paste(first_name, last_name),
      incumbent_party = case_when(
        party == "Democrat"   ~ "D",
        party == "Republican" ~ "R",
        TRUE                  ~ "I"
      )
    )
  try(write_csv(fl, cache), silent = TRUE)
  fl
}
