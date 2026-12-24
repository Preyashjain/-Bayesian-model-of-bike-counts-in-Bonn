# ============================================================================
#  Fit the model ladder, one change per step
# ----------------------------------------------------------------------------
#  What     M1 pooled Poisson ... M6 spatial Gaussian process
#  Input    data/processed/bike_daily.csv, data/processed/stations.csv
#  Output   models/*.rds   (delete a file to refit that model)
#  Run      Rscript R/10_model_ladder.R            all models
#           Rscript R/10_model_ladder.R m2 m3      only these
# ============================================================================

suppressPackageStartupMessages({ library(brms); library(dplyr); library(readr) })
source("R/model_data.R")          # gives `train` (2023-2024) and `test` (2025)
dir.create("models", showWarnings = FALSE)

wanted <- commandArgs(trailingOnly = TRUE)

report <- function(name, m, started) {
  np <- nuts_params(m)
  message(sprintf("%s: %.1f min | max Rhat %.3f | min ESS %.0f | divergences %d | treedepth 10 or more %d",
                  name, as.numeric(difftime(Sys.time(), started, units = "mins")),
                  max(rhat(m), na.rm = TRUE), min(neff_ratio(m), na.rm = TRUE) * ndraws(m),
                  sum(subset(np, Parameter == "divergent__")$Value),
                  sum(subset(np, Parameter == "treedepth__")$Value >= 10)))
}

fit <- function(name, formula, family, prior, ...) {
  if (length(wanted) > 0 && !name %in% wanted) return(invisible(NULL))
  started <- Sys.time()
  m <- brm(formula, data = train, family = family, prior = prior,
           backend = "cmdstanr", chains = 4, cores = min(4, parallel::detectCores()),
           iter = 2000, warmup = 1000, seed = 2026, refresh = 500,
           file = file.path("models", name), ...)
  report(name, m, started)
  invisible(m)
}

# Priors ----------------------------------------------------------------------
# Every parameter gets our own proper prior. Log scale, so exp() gives a factor.

p_fixed  <- prior(normal(7, 1.5), class = Intercept) +      # e^7 = 1,100 cyclists a day
            prior(normal(0, 0.5), class = b)                # a factor above 2.7 is implausible
p_sd     <- prior(exponential(1), class = sd)               # stations (and later days) differ
p_cor    <- prior(lkj(2), class = cor)                      # mildly against extreme correlations
p_shape  <- prior(gamma(2, 0.25), class = shape)            # small shape = strong overdispersion
p_season <- prior(exponential(1), class = sds)              # wiggliness of the yearly curve
p_zi     <- prior(normal(-3, 1), class = Intercept, dpar = zi) +   # outages are rare: about 5 %
            prior(exponential(1), class = sd, dpar = zi)
p_gp     <- prior(inv_gamma(2.15, 2.92), class = lscale, coef = gpx_kmy_km) +  # 95 % in 0.5-10 km
            prior(exponential(1), class = sdgp)

# Same models, easier to sample --------------------------------------------------
# brms writes a group effect as sd * z ("non-centred"). When the data say a lot about
# every group, sd and all z values can only move together, and the chains get stuck:
# M2 ended with Rhat 1.7, and M6 would need many hours. fit_centred() takes the Stan code
# that brms writes and changes two things. The model and the priors stay the same.
#   1. The group effects are the parameters themselves ("centred"): r ~ normal(0, sd).
#      For stations it is the total effect (average + deviation), which the data know best.
#   2. Zero-inflated models: days with cyclists are evaluated in one go, not one by one.
fit_centred <- function(name, formula, family, prior, metric = "diag_e", adapt_delta = 0.8, knots = NULL, thin = 1) {
  file <- file.path("models", paste0(name, ".rds"))
  if ((length(wanted) > 0 && !name %in% wanted) || file.exists(file)) return(invisible(NULL))
  started <- Sys.time()
  code <- as.character(make_stancode(formula, data = train, family = family, prior = prior, knots = knots))
  swap <- function(code, old, new) { stopifnot(grepl(old, code)); gsub(old, new, code) }

  start <- list(Intercept = 7, b = rep(0, 4))
  k <- regmatches(code, regexec("r_(\\d) = scale_r_cor", code))[[1]][2]
  if (!is.na(k)) {                 # station block: the parameter is average effect + deviation
    K <- function(x) gsub("K", k, x, fixed = TRUE)
    average <- "rep_matrix(append_col(Intercept - dot_product(means_X, b), transpose(b[1:(M_K - 1)])), N_K)"
    has_gp <- grepl("gp_exp_quad(Xgp_1", code, fixed = TRUE)
    code <- swap(code, K("r_K = scale_r_cor\\(z_K, sd_K, L_K\\);"), paste0(
      if (has_gp) "vector[Nsubgp_1] gp_pred_1 = gp_exp_quad(Xgp_1, sdgp_1[1], lscale_1[1], zgp_1);\n  ",
      K(paste0("r_K = transpose(z_K) - ", average, ";")),
      if (has_gp) K("\n  r_K[, 1] -= gp_pred_1[gp_at_station];")))
    code <- swap(code, K("target \\+= std_normal_lpdf\\(to_vector\\(z_K\\)\\);"),
      K("for (j in 1:N_K) target += multi_normal_cholesky_lpdf(to_vector(r_K[j]) | rep_vector(0, M_K), diag_pre_multiply(sd_K, L_K));"))
    if (has_gp) {
      code <- swap(code, "\n    vector\\[Nsubgp_1\\] gp_pred_1 = [^\n]*;", "")       # was in the model block
      code <- swap(code, "transformed data \\{", K("transformed data {\n  array[N_K] int gp_at_station; for (n in 1:N) gp_at_station[J_K[n]] = Jgp_1[n];"))
    }
    start[[K("z_K")]] <- matrix(c(7, 0, 0, 0), 4, 14)
    start[[K("sd_K")]] <- rep(0.3, 4)
  }
  single <- regmatches(code, regexec("r_(\\d)_1 = \\(sd_\\d\\[1\\] \\* \\(z_\\d\\[1\\]\\)\\);", code))[[1]][2]
  if (!is.na(single)) {                                     # one effect per station (M2) or per day (M5c, M6)
    code <- swap(code, paste0("r_", single, "_1 = \\(sd_\\d\\[1\\] \\* \\(z_\\d\\[1\\]\\)\\);"), sprintf("r_%s_1 = z_%s[1];", single, single))
    code <- swap(code, sprintf("target \\+= std_normal_lpdf\\(z_%s\\[1\\]\\);", single),
                 sprintf("target += normal_lpdf(z_%s[1] | 0, sd_%s[1]);", single, single))
  }
  if (grepl("zero_inflated_neg_binomial_log_logit_lpmf(Y[n]", code, fixed = TRUE)) {
    code <- swap(code, "transformed data \\{", paste("transformed data {",
      "  int N0 = 0; for (n in 1:N) N0 += Y[n] == 0;",
      "  array[N0] int zero; array[N - N0] int pos;",
      "  { int a = 0; int c = 0; for (n in 1:N) { if (Y[n] == 0) { a += 1; zero[a] = n; } else { c += 1; pos[c] = n; } } }", sep = "\n"))
    code <- swap(code, "for \\(n in 1:N\\) \\{\\s*target \\+= zero_inflated_neg_binomial_log_logit_lpmf\\(Y\\[n\\] \\| mu\\[n\\], shape, zi\\[n\\]\\);\\s*\\}",
      paste("target += neg_binomial_2_log_lpmf(Y[pos] | mu[pos], shape);",
            "    target += bernoulli_logit_lpmf(rep_array(0, N - N0) | zi[pos]);",
            "    for (n in zero) target += zero_inflated_neg_binomial_log_logit_lpmf(0 | mu[n], shape, zi[n]);", sep = "\n"))
  }

  samples <- cmdstanr::cmdstan_model(cmdstanr::write_stan_file(code))$sample(
    data = unclass(make_standata(formula, data = train, family = family, prior = prior, knots = knots)),
    chains = 4, parallel_chains = min(4, parallel::detectCores()), iter_warmup = 1000, iter_sampling = 1000 * thin, thin = thin,
    seed = 2026, refresh = 500, show_exceptions = FALSE, metric = metric, adapt_delta = adapt_delta,
    init = function() lapply(start, \(x) x + rnorm(length(x), 0, 0.05)))
  m <- brm(formula, data = train, family = family, prior = prior, backend = "cmdstanr", knots = knots, empty = TRUE)
  m$fit <- read_csv_as_stanfit(samples$output_files())
  m <- rename_pars(m)
  report(name, m, started)
  saveRDS(m, file)
}

# Models ----------------------------------------------------------------------

# M1  one curve for all stations
fit("m1", count ~ temp_z + rainy_day + weekend + public_holiday,
    poisson(), p_fixed)

# M2  + every station has its own level
fit_centred("m2", count ~ temp_z + rainy_day + weekend + public_holiday + (1 | station),
            poisson(), p_fixed + p_sd, metric = "dense_e")

# M3  + every station reacts in its own way to temperature, rain and weekends
fit_centred("m3", count ~ temp_z + rainy_day + weekend + public_holiday +
              (1 + temp_z + rainy_day + weekend | station),
            poisson(), p_fixed + p_sd + p_cor, metric = "dense_e")

# M4  + overdispersion: negative binomial instead of Poisson
fit("m4", count ~ temp_z + rainy_day + weekend + public_holiday +
      (1 + temp_z + rainy_day + weekend | station),
    negbinomial(), p_fixed + p_sd + p_cor + p_shape)

# M5  + zero inflation: outages get their own probability per station and quarter
fit("m5", bf(count ~ temp_z + rainy_day + weekend + public_holiday +
               (1 + temp_z + rainy_day + weekend | station),
             zi ~ 1 + (1 | station_quarter)),
    zero_inflated_negbinomial(), p_fixed + p_sd + p_cor + p_shape + p_zi)

# M5b + shared day effect: all stations have the same weather on the same day.
#     731 day effects mix slowly, so from here on the chains are 4 times longer and
#     every 4th draw is kept.
fit_centred("m5b", bf(count ~ temp_z + rainy_day + weekend + public_holiday +
                (1 + temp_z + rainy_day + weekend | station) + (1 | date),
              zi ~ 1 + (1 | station_quarter)),
    zero_inflated_negbinomial(), p_fixed + p_sd + p_cor + p_shape + p_zi, thin = 4)

# M5c + yearly curve, so temperature no longer has to stand in for the season
fit_centred("m5c", bf(count ~ temp_z + rainy_day + weekend + public_holiday +
                s(day_of_year, bs = "cc", k = 10) +
                (1 + temp_z + rainy_day + weekend | station) + (1 | date),
              zi ~ 1 + (1 | station_quarter)),
    zero_inflated_negbinomial(), p_fixed + p_sd + p_cor + p_shape + p_zi + p_season,
    knots = list(day_of_year = c(0.5, 366.5)), adapt_delta = 0.99, thin = 4)   # 0.8 gave 73 divergences

# M6  + Gaussian process: nearby stations may have similar levels.
#     scale = FALSE keeps the length-scale in kilometres.
fit_centred("m6", bf(count ~ temp_z + rainy_day + weekend + public_holiday +
               s(day_of_year, bs = "cc", k = 10) + gp(x_km, y_km, scale = FALSE) +
               (1 + temp_z + rainy_day + weekend | station) + (1 | date),
             zi ~ 1 + (1 | station_quarter)),
    zero_inflated_negbinomial(), p_fixed + p_sd + p_cor + p_shape + p_zi + p_season + p_gp,
    knots = list(day_of_year = c(0.5, 366.5)), adapt_delta = 0.95, thin = 4)
