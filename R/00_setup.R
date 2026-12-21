# ============================================================================
#  00 · Setup
# ----------------------------------------------------------------------------
#  What     Installs the R packages and CmdStan the project needs.
#  Input    nothing
#  Output   packages in your R library, CmdStan in ~/.cmdstan
#  Run      Rscript R/00_setup.R   (once per computer; safe to run again)
# ============================================================================

options(repos = c(
  stan = "https://stan-dev.r-universe.dev",   # cmdstanr is not on CRAN
  CRAN = "https://cloud.r-project.org"
))

packages <- c(
  "readr", "dplyr", "tidyr", "stringr", "lubridate", "jsonlite", "ggplot2", # data and plots
  "brms", "cmdstanr", "posterior", "bayesplot", "loo", "priorsense"         # Bayesian workflow
)

cores <- max(1, parallel::detectCores() - 1)   # leave one core free for the computer

missing <- setdiff(packages, rownames(installed.packages()))
if (length(missing) > 0) {
  message("Installing: ", paste(missing, collapse = ", "))
  Sys.setenv(MAKEFLAGS = paste0("-j", cores))
  install.packages(missing, Ncpus = cores)
}

still_missing <- setdiff(packages, rownames(installed.packages()))
if (length(still_missing) > 0) {
  stop("Could not install: ", paste(still_missing, collapse = ", "))
}

# CmdStan is the program that does the sampling; cmdstanr only talks to it.
if (is.null(cmdstanr::cmdstan_version(error_on_NA = FALSE))) {
  cmdstanr::install_cmdstan(cores = cores)
}
message("Ready. CmdStan ", cmdstanr::cmdstan_version())
