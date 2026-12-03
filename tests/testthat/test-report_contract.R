local_contract_report <- function(project) {
  report <- jsonlite::read_json(testthat::test_path("fixtures", "run-reports", "success.json"))
  report$scope$data_root <- project$path
  report$validation$assessments[[1]]$scope$data_root <- project$path
  path <- validation_report_path(project$path)
  jsonlite::write_json(report, path, auto_unbox = TRUE, null = "null")
  path
}

testthat::test_that("representative reports satisfy the backend contract and dashboard checks", {
  backend <- local_validation_backend()
  paths <- list.files(testthat::test_path("fixtures", "run-reports"),
    pattern = "[.]json$", full.names = TRUE
  )
  for (path in paths) {
    report <- jsonlite::read_json(path)
    testthat::expect_equal(read_validation_report(path, report$scope$data_root, backend), report)
  }
})

testthat::test_that("report support is explicit and independent of backend release metadata", {
  backend <- local_validation_backend()
  project <- local_validation_project()
  path <- local_contract_report(project)
  writeLines("99.0.0", file.path(backend, "VERSION"))
  testthat::expect_equal(read_validation_report(path, project$path, backend)$report_version, "0.1")
  testthat::expect_null(read_validation_report(
    file.path(project$path, "missing.json"),
    project$path, NULL
  ))
  for (version in list("0.2", "0.10", NULL, list("0.1"))) {
    report <- jsonlite::read_json(path)
    report$report_version <- version
    jsonlite::write_json(report, path, auto_unbox = TRUE, null = "null")
    before <- validation_report_bytes(path)
    testthat::expect_error(
      read_validation_report(path, project$path, backend),
      "Unsupported report version"
    )
    testthat::expect_identical(validation_report_bytes(path), before)
  }
})

testthat::test_that("unavailable or incompatible schemas block runs and retain reports", {
  backend <- local_validation_backend()
  project <- local_validation_project()
  path <- local_contract_report(project)
  before <- validation_report_bytes(path)
  schema_path <- validation_schema(backend)
  schema <- jsonlite::read_json(schema_path)
  testthat::expect_error(read_validation_report(path, project$path, NULL), "schema is unavailable")
  unlink(schema_path)
  testthat::expect_error(start_validation_run(backend, project), "schema is unavailable")
  testthat::expect_error(
    read_validation_report(path, project$path, backend), "schema is unavailable"
  )
  writeLines("{", schema_path)
  testthat::expect_error(start_validation_run(backend, project), "schema is not valid JSON")
  invalid <- schema
  invalid$definitions$commonReport$type <- "not-a-json-schema-type"
  jsonlite::write_json(invalid, schema_path, auto_unbox = TRUE, null = "null")
  testthat::expect_error(start_validation_run(backend, project), "schema is invalid")
  for (definition in c("commonReport", "collectionReport")) {
    changed <- schema
    changed$definitions[[definition]]$properties$report_version$const <- "0.2"
    jsonlite::write_json(changed, schema_path, auto_unbox = TRUE, null = "null")
    testthat::expect_error(start_validation_run(backend, project), "Unsupported OpenVQA schema")
  }
  jsonlite::write_json(list(title = "OpenVQA run reports 0.1"), schema_path, auto_unbox = TRUE)
  testthat::expect_error(start_validation_run(backend, project), "Unsupported OpenVQA schema")
  testthat::expect_identical(validation_report_bytes(path), before)
  testthat::expect_length(
    list.files(project$path, pattern = "^[.]validation-", all.files = TRUE), 0L
  )
})

testthat::test_that("the backend schema and dashboard scope checks are both enforced", {
  backend <- local_validation_backend()
  project <- local_validation_project()
  path <- local_contract_report(project)
  schema_path <- validation_schema(backend)
  schema <- jsonlite::read_json(schema_path)
  # A backend constraint must apply even when the report retains a supported version.
  schema$definitions$commonReport$required <- c(
    schema$definitions$commonReport$required, "new_backend_requirement"
  )
  schema$definitions$commonReport$properties$new_backend_requirement <- list(type = "string")
  jsonlite::write_json(schema, schema_path, auto_unbox = TRUE, null = "null")
  testthat::expect_error(
    read_validation_report(path, project$path, backend),
    "Report validation failed against the configured OpenVQA schema"
  )
  schema$definitions$commonReport$required <- utils::head(
    schema$definitions$commonReport$required, -1
  )
  jsonlite::write_json(schema, schema_path, auto_unbox = TRUE, null = "null")
  testthat::expect_error(read_validation_report(path, "/another/project", backend), "scope")
})

testthat::test_that("a schema update during execution cannot publish incompatible evidence", {
  backend <- local_validation_backend()
  project <- local_validation_project()
  initial <- start_validation_run(backend, project)
  withr::defer(cleanup_validation_run(initial))
  finish_validation(initial)
  before <- validation_report_bytes(initial$report_path)
  run <- start_validation_run(backend, project)
  withr::defer(cleanup_validation_run(run))
  schema_path <- validation_schema(backend)
  schema <- jsonlite::read_json(schema_path)
  schema$definitions$commonReport$properties$report_version$const <- "0.2"
  jsonlite::write_json(schema, schema_path, auto_unbox = TRUE, null = "null")
  finish_validation(run)
  testthat::expect_equal(run$status, "execution_error")
  testthat::expect_match(run$message, "Unsupported OpenVQA schema")
  testthat::expect_identical(validation_report_bytes(initial$report_path), before)
})
