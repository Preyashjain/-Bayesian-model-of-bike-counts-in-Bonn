# ============================================================================
#  Turn the fitted models into tables and figures
# ----------------------------------------------------------------------------
#  What     Convergence, LOO comparison, predictive checks, effects in percent,
#           effects per station, spatial Gaussian process, forecast for 2025
#  Input    models/m1.rds ... m6.rds   (from R/10_model_ladder.R)
#  Output   results/*.csv, figures/1*.png
#  Run      Rscript R/11_results.R
# ============================================================================

suppressPackageStartupMessages({
  library(brms); library(dplyr); library(readr); library(tidyr); library(ggplot2)
})
source("R/model_data.R")
dir.create("results", showWarnings = FALSE)
set.seed(2026)

steps <- c(m1  = "M1 pooled Poisson",   m2  = "M2 + station levels", m3  = "M3 + station effects",
           m4  = "M4 negative binomial", m5  = "M5 + zero inflation", m5b = "M5b + day effect",
           m5c = "M5c + season",         m6  = "M6 + spatial GP")
steps <- steps[file.exists(file.path("models", paste0(names(steps), ".rds")))]
load_fit <- function(name) readRDS(file.path("models", paste0(name, ".rds")))
final <- "m5c"                                   # model used for the headline results

blue <- "#257de0"; orange <- "#f47230"; grey <- "#b8b8b8"; ink <- "#191919"; ink2 <- "#666666"
theme_set(
  theme_minimal(base_size = 12) +
    theme(panel.grid.minor = element_blank(), panel.grid.major = element_line(colour = "#ececec", linewidth = 0.3),
          text = element_text(colour = ink), axis.text = element_text(colour = ink2),
          plot.title.position = "plot", plot.title = element_text(face = "bold"),
          plot.subtitle = element_text(colour = ink2), plot.caption = element_text(colour = ink2, hjust = 0),
          plot.caption.position = "plot", legend.position = "top", legend.justification = "left",
          strip.text = element_text(hjust = 0, face = "bold"),
          plot.background = element_rect(fill = "white", colour = NA)))
percent <- function(x) 100 * (exp(x) - 1)        # log scale -> change in percent
ci <- function(x) c(estimate = median(x), lower = quantile(x, 0.025, names = FALSE), upper = quantile(x, 0.975, names = FALSE))

# 1. Per model: convergence, LOO, predictive checks, effects -------------------

terms <- c(temp_z = "Temperature, +6.5 °C (1 SD)", rainy_day = "Rainy day (≥ 1 mm)",
           weekend = "Weekend", public_holiday = "Public holiday")
prop_zero <- function(y) mean(y == 0)
# Longest block of zero days at any station (rows are sorted by station and date)
longest_run <- function(y) max(tapply(y == 0, train$station, function(z) { r <- rle(z); max(0, r$lengths[r$values]) }))

loos <- list(); convergence <- list(); checks <- list(); effects <- list()
for (name in names(steps)) {
  m <- load_fit(name)
  stopifnot(nrow(m$data) == nrow(train), all(m$data$count == train$count))
  sm <- posterior::summarise_draws(posterior::as_draws(m), "rhat", "ess_bulk", "ess_tail")
  convergence[[name]] <- tibble(model = steps[[name]], max_rhat = max(sm$rhat, na.rm = TRUE),
    min_ess_bulk = min(sm$ess_bulk, na.rm = TRUE), min_ess_tail = min(sm$ess_tail, na.rm = TRUE),
    divergences = sum(subset(nuts_params(m), Parameter == "divergent__")$Value))

  loos[[name]] <- loo(m, cores = 2)

  yrep <- posterior_predict(m, ndraws = 500)
  checks[[name]] <- tibble(model = steps[[name]],
    sd = apply(yrep, 1, sd), zeros = 100 * apply(yrep, 1, prop_zero),
    longest_zero_run = apply(yrep, 1, longest_run), max = apply(yrep, 1, max))

  b <- as.data.frame(m, variable = paste0("b_", names(terms)))
  effects[[name]] <- bind_rows(lapply(names(terms), function(v)
    tibble(model = steps[[name]], term = terms[[v]], !!!ci(percent(b[[paste0("b_", v)]])))))
  message("summarised ", name); rm(m, yrep); gc(verbose = FALSE)
}

convergence <- bind_rows(convergence); effects <- bind_rows(effects); checks <- bind_rows(checks)
write_csv(convergence, "results/convergence.csv")
write_csv(effects, "results/effects_percent.csv")

comparison <- as.data.frame(loo_compare(loos))
comparison <- tibble(id = if ("model" %in% names(comparison)) as.character(comparison$model) else rownames(comparison),
                     elpd_diff = comparison$elpd_diff, se_diff = comparison$se_diff) |>
  mutate(model = steps[id],
         elpd_loo = sapply(id, \(i) loos[[i]]$estimates["elpd_loo", "Estimate"]),
         high_pareto_k = sapply(id, \(i) sum(loos[[i]]$diagnostics$pareto_k > 0.7))) |>
  select(model, elpd_loo, elpd_diff, se_diff, high_pareto_k)
write_csv(comparison, "results/loo_comparison.csv")

observed <- tibble(statistic = c("sd", "zeros", "longest_zero_run", "max"),
                   value = c(sd(train$count), 100 * prop_zero(train$count), longest_run(train$count), max(train$count)))
check_table <- checks |> pivot_longer(-model, names_to = "statistic") |>
  group_by(model, statistic) |> summarise(median = median(value), lower = quantile(value, 0.025), upper = quantile(value, 0.975), .groups = "drop") |>
  left_join(rename(observed, observed = value), by = "statistic")
write_csv(check_table, "results/predictive_checks.csv")

# Figure 10: what each step fixes
labels <- c(sd = "Spread of daily counts (SD)", zeros = "Days with zero cyclists (%)",
            longest_zero_run = "Longest block of zero days")
p <- check_table |> filter(statistic %in% names(labels)) |>
  mutate(statistic = factor(labels[statistic], levels = labels), model = factor(model, levels = rev(steps))) |>
  ggplot(aes(y = model)) +
  geom_vline(aes(xintercept = observed), colour = orange, linewidth = 0.9) +
  geom_linerange(aes(xmin = lower, xmax = upper), colour = blue, linewidth = 1.1) +
  geom_point(aes(x = median), colour = blue, size = 2.4) +
  facet_wrap(~statistic, scales = "free_x") +
  scale_x_continuous(labels = scales::label_comma(), expand = expansion(mult = c(0.05, 0.12))) +
  labs(title = "What each modelling step fixes", x = NULL, y = NULL,
       subtitle = "Blue: what the model simulates (median and 95 % interval). Orange: the real data, 2023 to 2024.")
ggsave("figures/10_what_each_step_fixes.png", p, width = 11, height = 4.6, dpi = 200)

# Figure 11: effects across the ladder
p <- effects |> mutate(model = factor(model, levels = rev(steps)), term = factor(term, levels = terms)) |>
  ggplot(aes(estimate, model)) +
  geom_vline(xintercept = 0, colour = grey) +
  geom_linerange(aes(xmin = lower, xmax = upper), colour = blue, linewidth = 1.1) +
  geom_point(colour = blue, size = 2.4) +
  facet_wrap(~term, scales = "free_x", ncol = 4) +
  labs(title = "Early models are far too sure of themselves", x = "Change in cyclists (%)", y = NULL,
       subtitle = "Effect at a typical station: median and 95 % interval. Where no line is visible, the interval is narrower than the dot.") +
  theme(plot.margin = margin(6, 14, 6, 6))
ggsave("figures/11_effects_by_model.png", p, width = 12, height = 4.6, dpi = 200)

# 2. Headline model: effects per station ---------------------------------------

m <- load_fit(final)
draws <- as.data.frame(m)
per_station <- bind_rows(lapply(c("weekend", "rainy_day", "temp_z"), function(v)
  bind_rows(lapply(stations$station, function(s)
    tibble(station = s, term = terms[[v]], !!!ci(percent(draws[[paste0("b_", v)]] + draws[[paste0("r_station[", s, ",", v, "]")]])))))))|>
  left_join(select(stations, station, name), by = "station")
write_csv(per_station, "results/effects_per_station_percent.csv")

station_plot <- function(which_term, title, file) {
  p <- per_station |> filter(term == which_term) |>
    mutate(label = reorder(paste(station, name), estimate),
           sign = case_when(upper < 0 ~ "Fewer cyclists", lower > 0 ~ "More cyclists", .default = "Not clear")) |>
    ggplot(aes(estimate, label, colour = sign)) +
    geom_vline(xintercept = 0, colour = grey) +
    geom_linerange(aes(xmin = lower, xmax = upper), linewidth = 1.1) + geom_point(size = 2.6) +
    scale_colour_manual(values = c("Fewer cyclists" = blue, "More cyclists" = orange, "Not clear" = grey), name = NULL) +
    labs(title = title, subtitle = paste0(steps[[final]], ": median and 95 % interval, 2023 to 2024"),
         x = "Change in cyclists (%)", y = NULL)
  ggsave(file, p, width = 8.5, height = 5.4, dpi = 200)
}
station_plot(terms[["weekend"]], "Weekends empty most routes; only one riverside route clearly gains", "figures/12_weekend_by_station.png")
station_plot(terms[["rainy_day"]], "Rain costs every route cyclists, but some lose twice as much", "figures/13_rain_by_station.png")

# Do routes that gain at weekends also lose more on rainy days?
r_name <- "cor_station__rainy_day__weekend"
if (r_name %in% names(draws)) write_csv(tibble(parameter = r_name, !!!ci(draws[[r_name]])), "results/rain_weekend_correlation.csv")
write_csv(tibble(parameter = c("shape", "sd_date", "sd_station_intercept"),
                 bind_rows(ci(draws$shape), ci(draws$sd_date__Intercept), ci(draws$sd_station__Intercept))), "results/final_model_scales.csv")

# Figure 14: yearly curve that is left after temperature is accounted for
season <- conditional_smooths(m)[[1]]
p <- ggplot(season, aes(day_of_year, percent(estimate__))) +
  geom_hline(yintercept = 0, colour = grey) +
  geom_ribbon(aes(ymin = percent(lower__), ymax = percent(upper__)), fill = blue, alpha = 0.18) +
  geom_line(colour = blue, linewidth = 1) +
  scale_x_continuous(breaks = c(1, 60, 121, 182, 244, 305), labels = c("Jan", "Mar", "May", "Jul", "Sep", "Nov")) +
  labs(title = "Seasonal pattern on top of temperature", subtitle = "Median and 95 % interval, relative to the yearly average",
       x = NULL, y = "Change in cyclists (%)")
ggsave("figures/14_season.png", p, width = 8.5, height = 4.4, dpi = 200)
rm(m, draws); gc(verbose = FALSE)

# 3. Spatial Gaussian process --------------------------------------------------

if ("m6" %in% names(steps)) {
  g <- as.data.frame(load_fit("m6"))
  lscale <- g[[grep("^lscale", names(g), value = TRUE)[1]]]; sdgp <- g[[grep("^sdgp", names(g), value = TRUE)[1]]]
  prior_draws <- 1 / rgamma(length(lscale), 2.15, rate = 2.92)
  gp_table <- tibble(parameter = c("length-scale (km), posterior", "length-scale (km), prior", "GP SD, posterior", "station SD, posterior"),
                     bind_rows(ci(lscale), ci(prior_draws), ci(sdgp), ci(g$sd_station__Intercept)))
  write_csv(gp_table, "results/gaussian_process.csv")
  p <- tibble(km = c(lscale, prior_draws), what = rep(c("Posterior", "Prior"), each = length(lscale))) |>
    filter(km < 15) |>
    ggplot(aes(km, colour = what, fill = what)) + geom_density(alpha = 0.15, linewidth = 1) +
    scale_colour_manual(values = c(Posterior = blue, Prior = grey), name = NULL) +
    scale_fill_manual(values = c(Posterior = blue, Prior = grey), name = NULL) +
    labs(title = "How far does similarity between stations reach?", x = "Length-scale of the Gaussian process (km)", y = "Density",
         subtitle = "Prior and posterior look almost the same: 14 stations are too few to learn the distance")
  ggsave("figures/15_gp_lengthscale.png", p, width = 8.5, height = 4.4, dpi = 200)
}

# 4. Forecast for 2025, which no model has seen ---------------------------------

forecast_one <- function(name) {
  m <- load_fit(name)
  yrep <- posterior_predict(m, newdata = test, allow_new_levels = TRUE, sample_new_levels = "gaussian", ndraws = 2000)
  ll <- log_lik(m, newdata = test, allow_new_levels = TRUE, sample_new_levels = "gaussian", ndraws = 2000)
  q <- apply(yrep, 2, quantile, c(0.025, 0.25, 0.5, 0.75, 0.975))
  score <- apply(ll, 2, \(x) max(x) + log(mean(exp(x - max(x)))))
  list(score = tibble(model = steps[[name]], log_score_per_day = mean(score),
                      median_abs_error = median(abs(q[3, ] - test$count)), mean_abs_error = mean(abs(q[3, ] - test$count)),
                      inside_50 = 100 * mean(test$count >= q[2, ] & test$count <= q[4, ]),
                      inside_95 = 100 * mean(test$count >= q[1, ] & test$count <= q[5, ])),
       q = q)
}
fc <- lapply(names(steps), forecast_one); names(fc) <- names(steps)
scores <- bind_rows(lapply(fc, `[[`, "score"))
write_csv(scores, "results/forecast_2025.csv")

show <- c("S02", "S08", "S14")
q <- fc[[final]]$q
p <- test |> mutate(lower = q[1, ], mid = q[3, ], upper = q[5, ], label = paste(station, name)) |>
  filter(station %in% show) |>
  group_by(station) |> complete(date = seq(as.Date("2025-01-01"), as.Date("2025-12-31"), by = "day")) |>
  tidyr::fill(label, .direction = "downup") |> ungroup() |>
  ggplot(aes(date)) +
  geom_ribbon(aes(ymin = lower, ymax = upper), fill = blue, alpha = 0.18) +
  geom_line(aes(y = mid), colour = blue, linewidth = 0.4, na.rm = TRUE) +
  geom_point(aes(y = count), colour = orange, size = 0.6, na.rm = TRUE) +
  facet_wrap(~label, ncol = 1, scales = "free_y") +
  scale_x_date(date_breaks = "2 months", date_labels = "%b", expand = c(0.01, 0)) +
  scale_y_continuous(labels = scales::label_comma()) +
  labs(title = "Predicting 2025 from 2023 and 2024", x = NULL, y = "Cyclists per day",
       subtitle = paste0(steps[[final]], ", given the actual 2025 weather. Orange: real counts. Blue: predicted median and 95 % interval."),
       caption = paste("The interval reaches down to zero because the model expects sensor outages on a few percent of days.",
                       "\nS14 has no usable data from 1 June to 28 August 2025 (sensor fault)."))
ggsave("figures/16_forecast_2025.png", p, width = 10, height = 7.5, dpi = 200)

print(as.data.frame(convergence), digits = 4); print(as.data.frame(comparison), digits = 5); print(as.data.frame(scores), digits = 3)
message("Results written to results/ and figures/")
