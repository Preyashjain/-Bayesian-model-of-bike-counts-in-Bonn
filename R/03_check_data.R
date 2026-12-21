# ============================================================================
#  03 · Check the data
# ----------------------------------------------------------------------------
#  What     Stops with an error if anything is wrong. The strongest checks compare our
#           sums with totals the city calculated itself.
#  Input    data/processed/*, data/raw/counts_*.csv
#  Output   a list of passed checks, ending in "All checks passed."
#  Run      Rscript R/03_check_data.R
# ============================================================================

if (!file.exists("ABDA.Rproj")) stop("Run this script from the project folder (the one with ABDA.Rproj).", call. = FALSE)

suppressPackageStartupMessages({
  library(readr); library(dplyr); library(tidyr); library(stringr); library(lubridate)
})
d <- read_csv("data/processed/bike_daily.csv", show_col_types = FALSE)
s <- read_csv("data/processed/stations.csv", show_col_types = FALSE)

check <- function(what, ok) {
  if (!isTRUE(ok)) stop("FAILED: ", what, call. = FALSE)
  message("ok   ", what)
}
year_total <- function(y, st) sum(d$count_raw[d$year == y & d$station %in% st], na.rm = TRUE)

# Shape
check("14 stations, 1461 days, every combination exactly once",
      nrow(d) == 14 * 1461 && n_distinct(d$station, d$date) == nrow(d))
check("every station has coordinates inside Bonn",
      nrow(s) == 14 && all(between(s$lon, 7.02, 7.21), between(s$lat, 50.63, 50.78)))

# City totals: 2024 has a "Summe" row per station
lines24 <- read_lines("data/raw/counts_2024.csv")
head24 <- str_split_1(str_subset(lines24, "^Time;"), ";")
sum24  <- str_split_1(str_subset(lines24, "^Summe;"), ";")
for (st in unique(d$station)) {
  city <- as.numeric(sum24[str_starts(head24, fixed(str_replace(st, "S", "5.")))])
  check(paste("2024 total of", st, "matches the city's Summe"),
        year_total(2024, st) == coalesce(city, 0))
}

# City totals: 2022, 2023 and 2025 have columns for each bridge
bridges <- list("Kennedybr\u00fccke" = c("S01", "S02"), "Nordbr\u00fccke" = c("S03", "S04"),
                "S\u00fcdbr\u00fccke" = c("S05", "S06"))
for (y in c(2022, 2023, 2025)) {
  lines <- read_lines(file.path("data/raw", paste0("counts_", y, ".csv")))
  h <- which(str_detect(lines[1:5], "^\ufeff?(Time|Z\u00e4hlstellenname);"))
  head <- str_split_1(lines[h], ";")
  body <- str_split_fixed(str_subset(lines[-(1:h)], "^\\d"), ";", length(head))
  for (b in names(bridges)) {
    city <- sum(suppressWarnings(as.numeric(body[, str_trim(head) == b])), na.rm = TRUE)
    check(paste(y, b, "matches the city's bridge total"), city > 0 && year_total(y, bridges[[b]]) == city)
  }
}

# Labels
check("usable counts exist exactly for 'ok' and 'zero' days",
      all(is.na(d$count) == !(d$status %in% c("ok", "zero"))))
check("zero days are zero, ok days are above zero",
      all(d$count[d$status == "zero"] == 0) && all(d$count[d$status == "ok"] > 0))
check("clock-change days are not marked as partial",
      !any(d$status == "partial day" & d$date %in% ymd(c("2022-03-27", "2023-03-26", "2024-03-31", "2025-03-30"))))

# Weather and calendar
check("no gaps in temperature, rain, sunshine or calendar",
      !anyNA(select(d, temp_mean, temp_max, rain_mm, sun_hours, weekend, public_holiday, school_holiday, lecture_period)))
check("weather values are plausible for Bonn",
      all(between(d$temp_mean, -20, 35), between(d$rain_mm, 0, 150), between(d$sun_hours, 0, 17)))
one_day <- distinct(d, date, year, weekday, weekend, public_holiday, school_holiday, lecture_period)
check("11 public holidays per year", all(count(one_day, year, wt = public_holiday)$n == 11))
day <- function(x) filter(one_day, date == ymd(x))
check("spot checks: 1 May 2024 is a Wednesday and a holiday, 31 Oct is not a holiday in NRW",
      day("2024-05-01")$weekday == "Wed" && day("2024-05-01")$public_holiday == 1 &&
        day("2024-10-31")$public_holiday == 0)
check("spot checks: lectures on 15 Jan 2024, none on 22 May 2024 (Pentecost) or 15 Aug 2024",
      day("2024-01-15")$lecture_period == 1 && day("2024-05-22")$lecture_period == 0 &&
        day("2024-08-15")$lecture_period == 0)
message("All checks passed.")
