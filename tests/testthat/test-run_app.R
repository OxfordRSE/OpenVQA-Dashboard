testthat::test_that("the launcher passes resolved settings to Shiny and golem", {
  path <- local_config_file()
  writeLines(c(
    "default:", "  openvqa_dir: '/local/OpenVQA'", "  projects_dir: '/local/projects'",
    "  shiny:", "    port: 8123"
  ), path)
  app <- run_app(config_file = path, options = list(port = 8124, launch.browser = FALSE))

  testthat::expect_s3_class(app, "shiny.appobj")
  testthat::expect_equal(app$options$host, "127.0.0.1")
  testthat::expect_equal(app$options$port, 8124)
  testthat::expect_false(app$options$launch.browser)
  testthat::expect_equal(app$appOptions$golem_options$openvqa_dir, "/local/OpenVQA")
  testthat::expect_equal(app$appOptions$golem_options$projects_dir, "/local/projects")
})

testthat::test_that("the directory entry point loads package code without Shiny helper warnings", {
  source <- normalizePath(testthat::test_path("..", ".."), winslash = "/")
  testthat::skip_if_not(file.exists(file.path(source, "app.R")), "Source-only entry point")
  app_dir <- withr::local_tempdir()
  file.copy(file.path(source, c("R", "inst", "DESCRIPTION", "NAMESPACE", "app.R")),
    app_dir,
    recursive = TRUE
  )
  writeLines(c("default:", "  theme_file: null"), file.path(app_dir, "config.yaml"))
  script <- withr::local_tempfile(fileext = ".R")
  writeLines(c(
    "options(sass.cache = FALSE)",
    "withCallingHandlers({",
    "  app <- shiny::shinyAppDir(commandArgs(trailingOnly = TRUE)[[1]])",
    "  stopifnot(inherits(app, 'shiny.appobj'), app$options$port == 8000)",
    "}, warning = function(warning) stop(conditionMessage(warning)))"
  ), script)
  result <- processx::run(file.path(R.home("bin"), "Rscript"),
    c("--vanilla", script, app_dir),
    env = c(
      R_CONFIG_ACTIVE = "default",
      R_LIBS = paste(.libPaths(), collapse = .Platform$path.sep)
    ),
    error_on_status = FALSE
  )
  testthat::expect_equal(result$status, 0L, info = result$stderr)
})
