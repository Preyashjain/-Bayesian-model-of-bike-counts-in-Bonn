library(brms); library(dplyr); library(readr); library(bayesplot)

d <- read_csv("data/processed/bike_daily.csv") |>
  filter(year %in% 2023:2024, !is.na(count)) |>
  mutate(temp_z = (temp_mean - mean(temp_mean)) / sd(temp_mean))

nrow(d)

# ---- M1: pooled Poisson ----
f1 <- bf(count ~ temp_z + rainy_day + weekend + public_holiday)
get_prior(f1, data = d, family = poisson())

p1 <- c(prior(normal(7, 1.5), class = Intercept),   # e^7 ≈ 1,100 cyclists/day
        prior(normal(0, 0.5), class = b))

dir.create("models", showWarnings = FALSE)

# Prior predictive check
m1_prior <- brm(f1, data = d, family = poisson(), prior = p1,
                sample_prior = "only", backend = "cmdstanr",
                chains = 4, cores = 4, iter = 2000, seed = 2026,
                file = "models/m1_prior")
pp_check(m1_prior, type = "stat", stat = "max") + ggplot2::scale_x_log10()

# Fit
m1 <- brm(f1, data = d, family = poisson(), prior = p1,
          backend = "cmdstanr", chains = 4, cores = 4,
          iter = 2000, seed = 2026, file = "models/m1")
summary(m1)
exp(fixef(m1))

# Posterior predictive checks
prop_zero <- function(y) mean(y == 0)
pp_check(m1, type = "stat", stat = "sd")
pp_check(m1, type = "stat", stat = "prop_zero")

loo(m1)
