# Launch an installed dashboard package from a directory containing config.yaml.
local({
  previous_profile <- Sys.getenv("R_CONFIG_ACTIVE", unset = NA_character_)
  Sys.setenv(R_CONFIG_ACTIVE = "production")
  on.exit(if (is.na(previous_profile)) {
    Sys.unsetenv("R_CONFIG_ACTIVE")
  } else {
    Sys.setenv(R_CONFIG_ACTIVE = previous_profile)
  }, add = TRUE)
  previous <- options(shiny.autoreload = FALSE, golem.app.prod = TRUE)
  on.exit(options(previous), add = TRUE)
  print(openvqadashboard::run_app(options = list(autoreload = FALSE, launch.browser = FALSE)))
})
