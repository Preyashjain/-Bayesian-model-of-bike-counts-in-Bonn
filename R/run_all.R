# ============================================================================
#  Run the whole data pipeline
# ----------------------------------------------------------------------------
#  What     Runs 01 to 04 in order and stops at the first error.
#           Run R/00_setup.R once per computer before this.
#  Input    nothing (downloads what is missing)
#  Output   data/raw/*, data/processed/*, figures/*.png
#  Run      Rscript R/run_all.R
# ============================================================================

if (!file.exists("ABDA.Rproj")) stop("Run this script from the project folder (the one with ABDA.Rproj).", call. = FALSE)

steps <- c("R/01_download.R", "R/02_build_data.R", "R/03_check_data.R", "R/04_figures.R")

for (step in steps) {
  message("\n== ", step, " ", strrep("=", max(0, 60 - nchar(step))))
  started <- Sys.time()
  status <- system2(file.path(R.home("bin"), "Rscript"), step)
  if (status != 0) stop(step, " failed. Fix it before running the next step.", call. = FALSE)
  message(sprintf("   done in %.1f s", as.numeric(difftime(Sys.time(), started, units = "secs"))))
}
message("\nPipeline finished: data/processed/ and figures/ are up to date.")
