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
  withr::local_envvar(OPENVQA_LAUNCH_TEST = "inherited")
  script <- withr::local_tempfile(fileext = ".R")
  writeLines(c(
    "message('Child R process started')",
    "stopifnot(Sys.getenv('OPENVQA_LAUNCH_TEST') == 'inherited')",
    "options(sass.cache = FALSE)",
    "withCallingHandlers({",
    "  loadNamespace('shiny')",
    "  message('Shiny loaded')",
    "  loadNamespace('pkgload')",
    "  message('pkgload loaded; constructing directory app')",
    "  app <- shiny::shinyAppDir(commandArgs(trailingOnly = TRUE)[[1]])",
    "  message('Directory app constructed')",
    "  stopifnot(inherits(app, 'shiny.appobj'), app$options$port == 8000)",
    "  message('Directory app checks passed')",
    "}, warning = function(warning) stop(conditionMessage(warning)))"
  ), script)
  result <- processx::run(file.path(R.home("bin"), "Rscript"),
    c("--vanilla", script, app_dir),
    # Replacing the environment drops R and runner settings needed by Windows dependencies.
    env = c(
      "current",
      R_CONFIG_ACTIVE = "default",
      R_LIBS = paste(.libPaths(), collapse = .Platform$path.sep)
    ),
    error_on_status = FALSE,
    timeout = 60
  )
  testthat::expect_equal(result$status, 0L, info = paste(result$stdout, result$stderr))
})

testthat::test_that("development launcher chooses its profile and restores caller settings", {
  launcher <- normalizePath(testthat::test_path("..", "..", "dev", "run_dev.R"),
    mustWork = FALSE
  )
  testthat::skip_if_not(file.exists(launcher), "Source-only development launcher")
  app_dir <- withr::local_tempdir()
  dir.create(file.path(app_dir, "R"))
  file.copy(file.path(dirname(dirname(launcher)), "R", "app_config.R"), file.path(app_dir, "R"))
  writeLines(
    c("default: {}", "development:", "  shiny:", "    autoreload: true"),
    file.path(app_dir, "config.yaml")
  )
  withr::local_dir(app_dir)
  withr::local_envvar(R_CONFIG_ACTIVE = "production")
  withr::local_options(list(shiny.autoreload = FALSE, golem.app.prod = TRUE))
  called <- new.env(parent = emptyenv())
  testthat::local_mocked_bindings(runApp = function(app_dir) {
    called$profile <- Sys.getenv("R_CONFIG_ACTIVE")
    called$autoreload <- getOption("shiny.autoreload")
    called$production <- getOption("golem.app.prod")
  }, .package = "shiny")
  source(launcher, local = new.env())
  testthat::expect_equal(called$profile, "development")
  testthat::expect_true(called$autoreload)
  testthat::expect_false(called$production)
  testthat::expect_equal(Sys.getenv("R_CONFIG_ACTIVE"), "production")
  testthat::expect_false(getOption("shiny.autoreload"))
  testthat::expect_true(getOption("golem.app.prod"))
})

testthat::test_that("production launcher loads source code without autoreload", {
  launcher <- normalizePath(testthat::test_path("..", "..", "run_prod.R"), mustWork = FALSE)
  testthat::skip_if_not(file.exists(launcher), "Source-only production launcher")
  withr::local_envvar(R_CONFIG_ACTIVE = "development")
  withr::local_options(list(shiny.autoreload = TRUE, golem.app.prod = FALSE))
  called <- new.env(parent = emptyenv())
  testthat::local_mocked_bindings(load_all = function(path, quiet, attach) {
    called$load <- list(path = path, quiet = quiet, attach = attach)
  }, .package = "pkgload")
  testthat::local_mocked_bindings(run_app = function(options) {
    called$profile <- Sys.getenv("R_CONFIG_ACTIVE")
    called$autoreload <- getOption("shiny.autoreload")
    called$production <- getOption("golem.app.prod")
    called$options <- options
    NULL
  }, .package = "openvqadashboard")
  utils::capture.output(source(launcher, local = new.env()))
  testthat::expect_equal(called$load, list(path = ".", quiet = TRUE, attach = FALSE))
  testthat::expect_equal(called$profile, "production")
  testthat::expect_false(called$autoreload)
  testthat::expect_true(called$production)
  testthat::expect_equal(called$options, list(autoreload = FALSE, launch.browser = FALSE))
  testthat::expect_equal(Sys.getenv("R_CONFIG_ACTIVE"), "development")
  testthat::expect_true(getOption("shiny.autoreload"))
  testthat::expect_false(getOption("golem.app.prod"))
})
