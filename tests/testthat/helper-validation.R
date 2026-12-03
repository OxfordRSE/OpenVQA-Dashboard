local_validation_project <- function(envir = parent.frame()) {
  root <- withr::local_tempdir(pattern = "project with spaces-", .local_envir = envir)
  dir.create(file.path(root, "assessment", "inputs"), recursive = TRUE)
  writeLines("original bytes", file.path(root, "assessment", "inputs", "source.csv"))
  list(name = "example", path = normalizePath(root, winslash = "/"))
}

finish_validation <- function(run) {
  deadline <- Sys.time() + 15
  while (run$status == "running" && Sys.time() < deadline) {
    poll_validation_run(run)
    Sys.sleep(0.02)
  }
  testthat::expect_false(run$status == "running", info = paste(run$stdout, run$stderr))
  invisible(run)
}

finish_server_validation <- function(session, run) {
  deadline <- Sys.time() + 15
  while (run$status == "running" && Sys.time() < deadline) {
    Sys.sleep(0.02)
    session$elapse(300)
  }
  testthat::expect_false(run$status == "running", info = paste(run$stdout, run$stderr))
}

local_csv_upload <- function(name, lines, envir = parent.frame()) {
  path <- withr::local_tempfile(fileext = ".csv", .local_envir = envir)
  writeLines(lines, path)
  data.frame(name = name, size = file.info(path)$size, type = "text/csv", datapath = path)
}
