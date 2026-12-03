#' Create a disposable collection with both qualifying projects and discovery decoys.
#'
#' @param envir Test environment whose cleanup removes the fixture.
#' @return The temporary collection root.
#' @noRd
local_project_collection <- function(envir = parent.frame()) {
  root <- withr::local_tempdir(.local_envir = envir)
  # Repeated names catch cross-project mix-ups; the deeper inputs folder must be ignored.
  for (path in c(
    "z_project/same/inputs", "a_project/same/inputs", "a_project/earlier/inputs",
    "unrelated/nested/deep/inputs", "a_project/no_inputs", "empty_project"
  )) {
    dir.create(file.path(root, path), recursive = TRUE)
  }
  writeLines("optional: true", file.path(root, "a_project", "params.yaml"))
  writeLines("unrelated", file.path(root, "notes.txt"))
  root
}

#' Create a disposable backend whose scripts fail if accidentally executed.
#'
#' @param envir Test environment whose cleanup removes the fixture.
#' @return The temporary backend root.
#' @noRd
local_backend <- function(envir = parent.frame()) {
  root <- withr::local_tempdir(.local_envir = envir)
  for (script in c("validate.R", "analyse.R")) {
    writeLines("stop('Backend code must never be loaded')", file.path(root, script))
  }
  writeLines("0.1.0", file.path(root, "VERSION"))
  root
}

local_directory_link <- function(target, link, envir = parent.frame()) {
  # Windows runners may lack symlink privileges; skip only the cases that require them.
  created <- tryCatch(
    {
      fs::link_create(target, link)
      TRUE
    },
    error = function(error) FALSE
  )
  testthat::skip_if_not(created, "Symbolic links are unavailable on this platform")
  # Remove links before withr deletes their parent directories, including Windows junctions.
  withr::defer(if (fs::is_link(link)) fs::link_delete(link), envir = envir)
  testthat::expect_true(unname(fs::is_link(link)))
  invisible(link)
}

local_validation_backend <- function(mode = "success", envir = parent.frame()) {
  backend <- local_backend(envir)
  upstream <- Sys.getenv("OPENVQA_TEST_BACKEND",
    unset = testthat::test_path("..", "..", "..", "OpenVQA")
  )
  schema <- file.path(upstream, "schema", "run-report.schema.json")
  if (!file.exists(schema)) {
    stop("Set OPENVQA_TEST_BACKEND to an OpenVQA checkout containing the report schema.")
  }
  dir.create(file.path(backend, "schema"))
  stopifnot(file.copy(schema, file.path(backend, "schema", "run-report.schema.json")))
  file.copy(testthat::test_path("fixtures", "validate.R"), file.path(backend, "validate.R"),
    overwrite = TRUE
  )
  for (template in c("success", "invalid", "error")) {
    file.copy(
      testthat::test_path("fixtures", "run-reports", paste0(template, ".json")),
      file.path(backend, paste0("report-", template, ".json"))
    )
  }
  writeLines(mode, file.path(backend, "mode"))
  writeLines(c(
    paste0(".libPaths(", deparse(dirname(find.package("jsonlite"))), ")"),
    'Sys.setenv(OPENVQA_FIXTURE_STARTUP = "activated", R_LIBS_USER = "backend-library")'
  ), file.path(backend, ".Rprofile"))
  backend
}
