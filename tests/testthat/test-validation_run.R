testthat::test_that("CLI validates source paths and saves reports in the source project", {
  backend <- local_validation_backend()
  project <- local_validation_project()
  withr::local_envvar(c(R_LIBS_USER = "dashboard-library", R_PROFILE_USER = "dashboard-profile"))
  run <- start_validation_run(backend, project, "assessment")
  withr::defer(cleanup_validation_run(run))
  testthat::expect_equal(dirname(run$pending_path), project$path)
  testthat::expect_equal(run$source, project$path)
  testthat::expect_false(file.exists(run$report_path))
  finish_validation(run)
  testthat::expect_equal(run$status, "success", info = run$message)
  testthat::expect_equal(run$report$scope$data_root, project$path)
  testthat::expect_equal(run$report$scope$requested_assessment, "assessment")
  testthat::expect_match(run$stdout, "backend startup: activated", fixed = TRUE)
  testthat::expect_match(run$stdout, "backend library: backend-library", fixed = TRUE)
  testthat::expect_match(run$stdout, project$path, fixed = TRUE)
  testthat::expect_match(run$stderr, "validator stderr", fixed = TRUE)
  testthat::expect_equal(
    readLines(file.path(project$path, "assessment", "inputs", "source.csv")),
    "original bytes"
  )
  cleanup_validation_run(run)
  testthat::expect_true(file.exists(run$report_path))
  testthat::expect_false(file.exists(run$pending_path))
  testthat::expect_identical(
    read_validation_report(run$report_path, project$path, backend), run$report
  )
})

testthat::test_that("assessment updates retain every untouched child and full reruns overwrite", {
  backend <- local_validation_backend()
  project <- local_validation_project()
  dir.create(file.path(project$path, "another", "inputs"), recursive = TRUE)
  initial <- start_validation_run(backend, project)
  withr::defer(cleanup_validation_run(initial))
  finish_validation(initial)
  previous <- initial$report$validation$assessments
  update <- start_validation_run(backend, project, "assessment")
  withr::defer(cleanup_validation_run(update))
  testthat::expect_true("--update-report" %in% update$process$get_cmdline())
  finish_validation(update)
  testthat::expect_equal(update$status, "success", info = update$message)
  testthat::expect_equal(update$report$report_type, "collection")
  children <- update$report$validation$assessments
  testthat::expect_identical(children[[1]], previous[[1]])
  testthat::expect_false(identical(children[[2]]$run_id, previous[[2]]$run_id))
  dir.create(file.path(project$path, "new", "inputs"), recursive = TRUE)
  append <- start_validation_run(backend, project, "new")
  withr::defer(cleanup_validation_run(append))
  finish_validation(append)
  testthat::expect_identical(append$report$validation$assessments[1:2], children)
  testthat::expect_length(append$report$validation$assessments, 3L)
  rerun <- start_validation_run(backend, project)
  withr::defer(cleanup_validation_run(rerun))
  testthat::expect_true("--overwrite" %in% rerun$process$get_cmdline())
  finish_validation(rerun)
  testthat::expect_equal(rerun$status, "success", info = rerun$message)
  testthat::expect_equal(rerun$report$report_type, "run")
})

testthat::test_that("selected update exit status describes the selected child only", {
  backend <- local_validation_backend("invalid")
  project <- local_validation_project()
  dir.create(file.path(project$path, "another", "inputs"), recursive = TRUE)
  initial <- start_validation_run(backend, project)
  withr::defer(cleanup_validation_run(initial))
  finish_validation(initial)
  writeLines("success", file.path(backend, "mode"))
  update <- start_validation_run(backend, project, "assessment")
  withr::defer(cleanup_validation_run(update))
  finish_validation(update)
  testthat::expect_equal(update$status, "success", info = update$message)
  testthat::expect_equal(validation_status(update$report, "another"), "invalid_data")
  testthat::expect_equal(validation_status(update$report, "assessment"), "success")
})

testthat::test_that("nonzero outcomes retain usable backend reports", {
  for (mode in c("invalid", "error")) {
    run <- start_validation_run(local_validation_backend(mode), local_validation_project())
    withr::defer(cleanup_validation_run(run))
    finish_validation(run)
    testthat::expect_equal(run$status, if (mode == "invalid") "invalid_data" else "execution_error")
    testthat::expect_type(run$report, "list")
    testthat::expect_true(file.exists(run$report_path))
  }
})

testthat::test_that("bad or missing new reports never replace saved evidence", {
  messages <- c(
    missing = "new report", malformed = "parse", unsupported = "Unsupported",
    partial = "validation", wrong_scope = "scope", mismatch = "exit status"
  )
  for (mode in names(messages)) {
    backend <- local_validation_backend()
    project <- local_validation_project()
    initial <- start_validation_run(backend, project)
    withr::defer(cleanup_validation_run(initial))
    finish_validation(initial)
    previous <- validation_report_bytes(initial$report_path)
    writeLines(mode, file.path(backend, "mode"))
    run <- start_validation_run(backend, project)
    withr::defer(cleanup_validation_run(run))
    finish_validation(run)
    testthat::expect_equal(run$status, "execution_error", info = mode)
    testthat::expect_null(run$report, info = mode)
    testthat::expect_match(run$message, messages[[mode]], info = mode)
    testthat::expect_identical(validation_report_bytes(run$report_path), previous)
  }
})

testthat::test_that("cancel restores previous results even after the pending report is written", {
  backend <- local_validation_backend()
  project <- local_validation_project()
  initial <- start_validation_run(backend, project)
  withr::defer(cleanup_validation_run(initial))
  finish_validation(initial)
  previous <- validation_report_bytes(initial$report_path)
  writeLines("written_then_wait", file.path(backend, "mode"))
  run <- start_validation_run(backend, project)
  withr::defer(cleanup_validation_run(run))
  deadline <- Sys.time() + 10
  while (!grepl("Pending report written", run$stdout, fixed = TRUE) && Sys.time() < deadline) {
    poll_validation_run(run)
    Sys.sleep(0.02)
  }
  testthat::expect_true(run$process$is_alive())
  testthat::expect_false(identical(validation_report_bytes(run$pending_path), previous))
  cleanup_validation_run(run)
  cleanup_validation_run(run)
  testthat::expect_equal(run$status, "cancelled")
  testthat::expect_false(run$process$is_alive())
  testthat::expect_false(file.exists(run$pending_path))
  testthat::expect_identical(validation_report_bytes(run$report_path), previous)
  testthat::expect_identical(run$report, initial$report)
  writeLines("success", file.path(backend, "mode"))
  finished <- start_validation_run(backend, project)
  withr::defer(cleanup_validation_run(finished))
  finished$process$wait(timeout = 10000)
  cleanup_validation_run(finished)
  testthat::expect_identical(validation_report_bytes(finished$report_path), previous)
})

testthat::test_that("cancellation without previous evidence leaves no saved report", {
  run <- start_validation_run(local_validation_backend("slow"), local_validation_project())
  withr::defer(cleanup_validation_run(run))
  cleanup_validation_run(run)
  testthat::expect_equal(run$status, "cancelled")
  testthat::expect_null(run$report)
  testthat::expect_false(file.exists(run$report_path))
  testthat::expect_false(file.exists(run$pending_path))
})

testthat::test_that("concurrent edits and incorrect assessment merges retain saved evidence", {
  backend <- local_validation_backend()
  project <- local_validation_project()
  dir.create(file.path(project$path, "another", "inputs"), recursive = TRUE)
  initial <- start_validation_run(backend, project)
  withr::defer(cleanup_validation_run(initial))
  finish_validation(initial)
  previous <- validation_report_bytes(initial$report_path)
  writeLines("changed_others", file.path(backend, "mode"))
  update <- start_validation_run(backend, project, "assessment")
  withr::defer(cleanup_validation_run(update))
  finish_validation(update)
  testthat::expect_match(update$message, "changed other", fixed = TRUE)
  testthat::expect_identical(validation_report_bytes(initial$report_path), previous)
  writeLines("success", file.path(backend, "mode"))
  concurrent <- start_validation_run(backend, project)
  withr::defer(cleanup_validation_run(concurrent))
  writeLines("external edit", concurrent$report_path)
  finish_validation(concurrent)
  testthat::expect_match(concurrent$message, "changed during", fixed = TRUE)
  testthat::expect_equal(readLines(concurrent$report_path), "external edit")
})

testthat::test_that("report symlinks are refused without changing their targets", {
  project <- local_validation_project()
  target <- withr::local_tempfile()
  writeLines("unrelated file", target)
  path <- validation_report_path(project$path)
  local_directory_link(target, path)
  testthat::expect_error(validation_report_bytes(path), "symbolic link")
  run <- NULL
  withr::defer(cleanup_validation_run(run))
  testthat::expect_error(
    run <- start_validation_run(local_validation_backend(), project),
    "symbolic link"
  )
  testthat::expect_equal(readLines(target), "unrelated file")
})

testthat::test_that("stored statuses distinguish warnings incomplete coverage and unrun stages", {
  report <- jsonlite::read_json(testthat::test_path("fixtures", "run-reports", "success.json"))
  testthat::expect_equal(validation_status(report, "assessment"), "success")
  testthat::expect_equal(validation_status(report, c("assessment", "missing")), "partial")
  testthat::expect_equal(validation_status(report, "missing"), "not_validated")
  report$validation$assessments[[1]]$validation$stages[[1]]$checks[[1]]$severity <- "warning"
  testthat::expect_equal(validation_status(report, "assessment"), "warning")
  invalid <- jsonlite::read_json(testthat::test_path("fixtures", "run-reports", "invalid.json"))
  testthat::expect_match(as.character(validation_report_ui(invalid)), "skipped", fixed = TRUE)
  mixed <- jsonlite::read_json(testthat::test_path("fixtures", "run-reports", "mixed.json"))
  testthat::expect_match(as.character(validation_report_ui(mixed)), "not_run", fixed = TRUE)
  testthat::expect_equal(validation_status(mixed), "execution_error")
  testthat::expect_match(as.character(validation_indicator("running")), "spinner-border",
    fixed = TRUE
  )
  testthat::expect_match(as.character(validation_report_ui(report, expected = "missing")),
    "Not validated yet",
    fixed = TRUE
  )
})


testthat::test_that("dangling report links are refused rather than treated as missing", {
  project <- local_validation_project()
  target <- withr::local_tempfile()
  writeLines("temporary target", target)
  path <- validation_report_path(project$path)
  local_directory_link(target, path)
  unlink(target)
  testthat::expect_false(file.exists(target))
  testthat::expect_error(validation_report_bytes(path), "symbolic link")
})
