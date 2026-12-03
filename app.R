# Reload package code in its namespace rather than treating R/ as loose Shiny helpers.
pkgload::load_all(".", quiet = TRUE, attach = FALSE)
openvqadashboard::run_app()
