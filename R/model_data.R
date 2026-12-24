# Prepares the data for the models. Loaded by 10_model_ladder.R and 11_results.R.
#   train  2023 and 2024, used for fitting
#   test   2025, only used to check predictions

bike <- readr::read_csv("data/processed/bike_daily.csv", show_col_types = FALSE)
stations <- readr::read_csv("data/processed/stations.csv", show_col_types = FALSE)

bike <- bike |>
  dplyr::filter(year %in% 2023:2025, !is.na(count)) |>
  dplyr::left_join(dplyr::select(stations, station, x_km, y_km), by = "station") |>
  dplyr::mutate(station_quarter = paste0(station, "_", year, "Q", (as.integer(format(date, "%m")) + 2) %/% 3))

train <- dplyr::filter(bike, year %in% 2023:2024)
test  <- dplyr::filter(bike, year == 2025)

# 2025 is scaled with the 2023-2024 mean and SD, so no test information leaks in.
temp_mean_train <- mean(train$temp_mean)
temp_sd_train   <- sd(train$temp_mean)            # about 6.5 degrees
train$temp_z <- (train$temp_mean - temp_mean_train) / temp_sd_train
test$temp_z  <- (test$temp_mean  - temp_mean_train) / temp_sd_train
