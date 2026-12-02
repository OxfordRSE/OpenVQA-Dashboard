# Run from the repository root; rv activates through .Rprofile.
local({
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
