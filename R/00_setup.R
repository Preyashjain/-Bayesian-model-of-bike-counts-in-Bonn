# Installs everything the project needs. Run once per computer:
#   Rscript R/00_setup.R
# Already installed packages are skipped, so it is safe to run again.

options(repos = c(
  stan = "https://stan-dev.r-universe.dev",   # cmdstanr is not on CRAN
  CRAN = "https://cloud.r-project.org"
))

packages <- c(
  "readr", "dplyr", "tidyr", "stringr", "lubridate", "jsonlite", "ggplot2", # data and plots
  "brms", "cmdstanr", "posterior", "bayesplot", "loo", "priorsense"         # Bayesian workflow
)

missing <- setdiff(packages, rownames(installed.packages()))
if (length(missing) > 0) {
  message("Installing: ", paste(missing, collapse = ", "))
  Sys.setenv(MAKEFLAGS = "-j2")
  install.packages(missing, Ncpus = 4)
}

still_missing <- setdiff(packages, rownames(installed.packages()))
if (length(still_missing) > 0) {
  stop("Could not install: ", paste(still_missing, collapse = ", "))
}

# CmdStan is the program that does the sampling; cmdstanr only talks to it.
if (is.null(cmdstanr::cmdstan_version(error_on_NA = FALSE))) {
  cmdstanr::install_cmdstan(cores = 4)
}
message("Ready. CmdStan ", cmdstanr::cmdstan_version())
