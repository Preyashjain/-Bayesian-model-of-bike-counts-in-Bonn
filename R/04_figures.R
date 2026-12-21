# ============================================================================
#  04 · Figures
# ----------------------------------------------------------------------------
#  What     Describes the data (no models yet).
#  Input    data/processed/*
#  Output   figures/*.png
#  Run      Rscript R/04_figures.R
# ============================================================================

if (!file.exists("ABDA.Rproj")) stop("Run this script from the project folder (the one with ABDA.Rproj).", call. = FALSE)

suppressPackageStartupMessages({ library(readr); library(dplyr); library(ggplot2) })
d <- read_csv("data/processed/bike_daily.csv", show_col_types = FALSE) |>
  mutate(label = paste(station, name))
stations <- read_csv("data/processed/stations.csv", show_col_types = FALSE)

blue <- "#257de0"; orange <- "#f47230"; aqua <- "#00b894"; grey <- "#d4d4d4"
ink <- "#191919"; ink2 <- "#666666"
theme_set(
  theme_minimal(base_size = 11) +
    theme(panel.grid.minor = element_blank(), panel.grid.major = element_line(colour = "#ececec", linewidth = 0.3),
          text = element_text(colour = ink), axis.text = element_text(colour = ink2),
          plot.title.position = "plot", plot.title = element_text(face = "bold"),
          plot.subtitle = element_text(colour = ink2), plot.caption = element_text(colour = ink2, hjust = 0),
          plot.caption.position = "plot", legend.position = "top", legend.justification = "left",
          plot.background = element_rect(fill = "white", colour = NA))
)
credit <- "Counts: Bundesstadt Bonn, CC0."
dir.create("figures", showWarnings = FALSE)

# 1. What we have for each station and day
groups <- c(ok = "Usable count", zero = "Zero", "no data" = "No data",
            "partial day" = "Excluded (sensor fault or partial day)",
            "sensor fault" = "Excluded (sensor fault or partial day)")
p1 <- d |>
  mutate(group = factor(groups[status], levels = unique(groups))) |>
  ggplot(aes(date, reorder(label, desc(label)), fill = group)) +
  geom_tile(height = 0.72, width = 1) +
  scale_fill_manual(values = setNames(c(blue, orange, grey, aqua), unique(groups)), name = NULL) +
  scale_x_date(expand = c(0, 0), date_breaks = "1 year", date_labels = "%Y") +
  labs(title = "Most zeros come in long blocks, not on scattered days",
       subtitle = "Status of every station-day, 2022 to 2025", x = NULL, y = NULL,
       caption = paste(credit, "S12 is left out because it never delivered data.")) +
  theme(panel.grid = element_blank())
ggsave("figures/01_data_status.png", p1, width = 10, height = 5, dpi = 200)

# 2. Daily counts per station
p2 <- ggplot(d, aes(date, count)) +
  geom_line(colour = blue, linewidth = 0.2, na.rm = TRUE) +
  geom_point(data = filter(d, status == "zero"), colour = orange, size = 0.5) +
  facet_wrap(~label, ncol = 3, scales = "free_y") +
  scale_x_date(date_breaks = "1 year", date_labels = "%Y") +
  scale_y_continuous(labels = scales::label_comma(), limits = c(0, NA)) +
  labs(title = "Daily cyclists at each counting station",
       subtitle = "Orange: days recorded as zero. Gaps: no usable count. Each panel has its own vertical scale.",
       x = NULL, y = "Cyclists per day", caption = credit)
ggsave("figures/02_daily_counts.png", p2, width = 10, height = 11, dpi = 200)

# 3. Where the stations are
typical <- d |> filter(status == "ok") |> group_by(station) |> summarise(median = median(count))
label_left <- c("S02", "S03", "S05", "S07", "S09", "S11", "S13")
label_up <- c(S03 = -0.15, S04 = 0.15, S10 = 0.1, S11 = 0.15, S02 = -0.1)   # keeps close labels apart
p3 <- stations |>
  left_join(typical, by = "station") |>
  mutate(left = station %in% label_left,
         label_x = x_km + if_else(left, -0.45, 0.45),
         label_y = y_km + coalesce(label_up[station], 0)) |>
  ggplot(aes(x_km, y_km)) +
  geom_point(aes(size = median), colour = blue, alpha = 0.75) +
  geom_text(aes(label_x, label_y, label = paste(station, name), hjust = as.integer(left)), size = 3, colour = ink) +
  coord_fixed(xlim = c(-6, 9), ylim = c(-7, 4.8)) +
  scale_size_area(max_size = 8, name = "Median cyclists per day", labels = scales::label_comma()) +
  labs(title = "Bonn's bicycle counters",
       subtitle = "Kilometres east and north of the city centre (50.73 N, 7.11 E)", x = "km east", y = "km north",
       caption = paste("Locations and counts: Bundesstadt Bonn, CC0. Medians over days with a count above zero, 2022 to 2025."))
ggsave("figures/03_station_map.png", p3, width = 9, height = 7, dpi = 200)
message("3 figures written to figures/")
