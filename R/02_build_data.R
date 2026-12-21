# ============================================================================
#  02 · Build the analysis table
# ----------------------------------------------------------------------------
#  What     Turns the raw files into one table: one row per station and day.
#  Input    data/raw/*, data/external/calendar.csv
#  Output   data/processed/bike_daily.csv, data/processed/stations.csv
#  Run      Rscript R/02_build_data.R
# ============================================================================

if (!file.exists("ABDA.Rproj")) stop("Run this script from the project folder (the one with ABDA.Rproj).", call. = FALSE)

suppressPackageStartupMessages({
  library(readr); library(dplyr); library(tidyr); library(stringr); library(lubridate)
})

# 1. Bike counts -------------------------------------------------------------

# "1. Jan. 2024 00:00" -> 2024-01-01. Only the 2024 file writes dates like this.
# Months are matched on their first three letters with umlauts removed ("März" -> "Mar"),
# so this also works on computers whose R session is not in UTF-8.
german_months <- c(Jan = 1, Feb = 2, Mar = 3, Apr = 4, Mai = 5, Jun = 6, Jul = 7,
                   Aug = 8, Sep = 9, Okt = 10, Nov = 11, Dez = 12)
parse_day <- function(x, year) {
  if (year == 2022) return(ymd(str_sub(x, 1, 10)))
  if (year != 2024) return(dmy(str_sub(x, 1, 10)))
  p <- str_match(x, "^(\\d+)\\. ([^ .]+)\\.? (\\d{4}) ")
  month <- str_sub(stringi::stri_trans_general(p[, 3], "Latin-ASCII"), 1, 3)
  make_date(as.integer(p[, 4]), german_months[month], as.integer(p[, 2]))
}

read_counts <- function(year) {
  file <- file.path("data/raw", paste0("counts_", year, ".csv"))
  # The line with the station names starts with "Time" (2022: "Zaehlstellenname").
  top <- read_lines(file, n_max = 5)
  header_line <- which(str_detect(top, "^\ufeff?(Time|Z\u00e4hlstellenname);"))
  stations <- str_split_1(top[header_line], ";")

  raw <- read_delim(file, delim = ";", skip = header_line, col_names = FALSE,
                    col_types = cols(.default = "c"), show_col_types = FALSE)

  # Keep only columns named "5.xx ...". This drops the bridge totals and "Summe".
  is_station <- which(str_detect(stations, "^5\\.\\d\\d "))
  raw <- raw |>
    select(time = 1, all_of(is_station)) |>
    filter(str_detect(time, "^\\d")) |>          # drops 2022's second header and 2024's "Summe" row
    mutate(date = parse_day(time, year))
  if (anyNA(raw$date)) stop(year, ": could not read the date '", raw$time[is.na(raw$date)][1], "'")

  raw |>
    select(-time) |>
    pivot_longer(-date, names_to = "column", values_to = "n") |>
    # "5.10 BN - ..." becomes "S10". A plain "5.10" would be read back as the number 5.1.
    mutate(station = str_replace(stations[as.integer(str_remove(column, "X"))], "^5\\.(\\d\\d).*", "S\\1"),
           n = as.integer(n)) |>
    # 2022 has several channels per station (directions, lanes). They count
    # different cyclists, so adding them up is right: the sums equal the city's
    # own bridge totals (checked in 03_check_data.R).
    group_by(station, date) |>
    summarise(count = sum(n, na.rm = TRUE),
              share_reported = mean(!is.na(n)), .groups = "drop")
}

counts <- bind_rows(lapply(2022:2025, read_counts)) |>
  filter(station != "S12")                       # never delivered a single value

# Every station gets a row for every day, also when a file leaves it out.
counts <- counts |>
  complete(station, date = seq(ymd("2022-01-01"), ymd("2025-12-31"), by = "day"),
           fill = list(count = 0L, share_reported = 0))

# 2. Label the quality of each station-day ------------------------------------

# When the clocks go forward the day has 23 hours, so 23/24 is complete.
fault_s14 <- interval(ymd("2025-06-01"), ymd("2025-08-28"))

counts <- counts |>
  mutate(status = case_when(
    share_reported == 0                         ~ "no data",
    station == "S14" & date %within% fault_s14 ~ "sensor fault",  # thousands per hour at night
    share_reported < 0.95                       ~ "partial day",   # total would be too low
    count == 0                                  ~ "zero",
    .default                                    = "ok"
  )) |>
  # Length of the block of zero days this day belongs to (0 if not a zero day).
  arrange(station, date) |>
  group_by(station) |>
  mutate(block = consecutive_id(status == "zero")) |>
  group_by(station, block) |>
  mutate(zero_run = if_else(status == "zero", n(), 0L)) |>
  ungroup() |>
  # Zeros stay in. Only days without a usable total become missing.
  mutate(count_raw = if_else(status == "no data", NA, count),
         count = if_else(status %in% c("ok", "zero"), count, NA)) |>
  select(station, date, count, status, zero_run, count_raw)

# 3. Stations -----------------------------------------------------------------

geo <- jsonlite::fromJSON(
  read_file("data/raw/stations.geojson", locale = locale(encoding = "ISO-8859-15"))
)$features
xy <- do.call(rbind, geo$geometry$coordinates)
lon0 <- 7.11; lat0 <- 50.73                      # centre of Bonn

stations <- tibble(station = sprintf("S%02d", geo$properties$station_nr),
                   name = str_remove(geo$properties$lage, "^BN - "),
                   lon = xy[, 1], lat = xy[, 2]) |>
  semi_join(counts, by = "station") |>
  # Kilometres east and north of the centre, for the Gaussian process.
  mutate(x_km = (lon - lon0) * 111.32 * cos(lat0 * pi / 180),
         y_km = (lat - lat0) * 111.32) |>
  arrange(station)

# 4. Weather ------------------------------------------------------------------

read_dwd <- function(id) {
  zip <- file.path("data/raw", paste0("dwd_", id, ".zip"))
  file <- str_subset(unzip(zip, list = TRUE)$Name, "^produkt_klima_tag")
  read_delim(unz(zip, file), delim = ";", trim_ws = TRUE, na = "-999",
             col_types = cols(.default = "d", MESS_DATUM = "c", eor = "c")) |>
    transmute(date = ymd(MESS_DATUM), temp = TMK, temp_max = TXK, rain = RSK, sun = SDK, wind = FM)
}
heiderhof <- read_dwd("00603")                   # nearest station, but it records no sunshine
airport   <- read_dwd("02667")                   # used for sunshine and to fill single gaps

weather <- heiderhof |>
  select(-sun) |>
  left_join(airport, by = "date", suffix = c("", "_airport")) |>
  transmute(date,
            temp_mean = coalesce(temp, temp_airport),
            temp_max  = coalesce(temp_max, temp_max_airport),
            rain_mm   = coalesce(rain, rain_airport),
            rain_filled = is.na(rain) & !is.na(rain_airport),
            rainy_day = as.integer(rain_mm >= 1),
            sun_hours = sun,
            wind_mean = coalesce(wind, wind_airport))

# 5. Calendar -----------------------------------------------------------------

calendar <- read_csv("data/external/calendar.csv", show_col_types = FALSE)
in_period <- function(date, which_type) {
  p <- filter(calendar, type == which_type)
  as.integer(vapply(date, \(d) any(d >= p$start & d <= p$end), logical(1)))
}

days <- tibble(date = unique(counts$date)) |>
  mutate(year = year(date),
         weekday = c("Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun")[wday(date, week_start = 1)],
         weekend = as.integer(wday(date, week_start = 1) >= 6),
         day_of_year = yday(date),
         public_holiday = in_period(date, "public_holiday"),
         school_holiday = in_period(date, "school_holiday"),
         lecture_period = as.integer(in_period(date, "lecture_period") == 1 &
                                       in_period(date, "lecture_break") == 0)) |>
  left_join(weather, by = "date")

# 6. Join and save --------------------------------------------------------------

bike_daily <- counts |>
  left_join(select(stations, station, name), by = "station") |>
  left_join(days, by = "date") |>
  relocate(name, .after = station)

dir.create("data/processed", showWarnings = FALSE)
write_csv(bike_daily, "data/processed/bike_daily.csv")
write_csv(stations, "data/processed/stations.csv")
message(nrow(bike_daily), " station-days written, ", sum(!is.na(bike_daily$count)), " with a usable count.")
