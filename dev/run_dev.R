# Run from the repository root; rv activates through .Rprofile.
local({
  previous_profile <- Sys.getenv("R_CONFIG_ACTIVE", unset = NA_character_)
  Sys.setenv(R_CONFIG_ACTIVE = "development")
  on.exit(if (is.na(previous_profile)) {
    Sys.unsetenv("R_CONFIG_ACTIVE")
  } else {
    Sys.setenv(R_CONFIG_ACTIVE = previous_profile)
  }, add = TRUE)
  source("R/app_config.R", local = TRUE)
  settings <- read_app_config()
  # A directory app lets Shiny reload R/; an already-created app object cannot do so.
  previous <- options(
    shiny.autoreload = settings$shiny$autoreload,
    golem.app.prod = FALSE
  )
  on.exit(options(previous), add = TRUE)
  shiny::runApp(".")
})
