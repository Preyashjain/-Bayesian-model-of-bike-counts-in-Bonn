# ============================================================================
#  01 · Download
# ----------------------------------------------------------------------------
#  What     Fetches the raw data. Files already in data/raw are kept, so the project
#           still works if a source goes offline (the city's map service did).
#  Input    the internet
#  Output   data/raw/*
#  Run      Rscript R/01_download.R
# ============================================================================

if (!file.exists("ABDA.Rproj")) stop("Run this script from the project folder (the one with ABDA.Rproj).", call. = FALSE)

raw <- "data/raw"
dir.create(raw, recursive = TRUE, showWarnings = FALSE)

bonn <- "https://opendata.bonn.de/sites/default/files/"
dwd  <- paste0("https://opendata.dwd.de/climate_environment/CDC/observations_germany/",
               "climate/daily/kl/historical/")

files <- c(
  # Bike counts, City of Bonn, CC0. 2022 only exists in 15-minute steps.
  "counts_2022.csv" = paste0(bonn, "FahrradBonn2022.csv"),
  "counts_2023.csv" = paste0(bonn, "Fahrradzaehlstellen2023_stuendlich.csv"),
  "counts_2024.csv" = paste0(bonn, "MessergebnisseFahrradzaehlstationenStundenauswertung2024.csv"),
  "counts_2025.csv" = paste0(bonn, "fahrradzaehldatenbonn2025.csv"),

  # Station coordinates, City of Bonn, CC0. The original address
  # (stadtplan.bonn.de/geojson?Thema=22640) has been offline since July 2025,
  # so this is the Internet Archive's copy from 16 March 2025.
  "stations.geojson" = paste0("https://web.archive.org/web/20250316102522id_/",
                              "https://stadtplan.bonn.de/geojson?Thema=22640"),

  # Daily weather, Deutscher Wetterdienst.
  "dwd_00603.zip" = paste0(dwd, "tageswerte_KL_00603_19860801_20251231_hist.zip"), # Koenigswinter-Heiderhof
  "dwd_02667.zip" = paste0(dwd, "tageswerte_KL_02667_19570701_20251231_hist.zip")  # Koeln/Bonn airport
)

options(timeout = 300)
for (name in names(files)) {
  target <- file.path(raw, name)
  if (file.exists(target)) next
  message("Downloading ", name)
  partial <- paste0(target, ".part")
  download.file(files[[name]], partial, mode = "wb", quiet = TRUE)
  file.rename(partial, target)
}
message("Raw data complete: ", length(list.files(raw)), " files.")
