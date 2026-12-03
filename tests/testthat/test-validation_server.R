testthat::test_that("cancel immediately replaces the workspace action and restores saved results", {
  root <- local_project_collection()
  backend_path <- local_validation_backend()
  retained <- new.env()
  shiny::testServer(app_server, {
    shiny::shinyOptions(golem_options = list(openvqa_dir = backend_path, projects_dir = root))
    session$setInputs(project_1 = 1)
    session$setInputs(validate_run = 1)
    initial <- validation_run()
    finish_server_validation(session, initial)
    previous <- validation_report_bytes(initial$report_path)
    writeLines("slow", file.path(backend_path, "mode"))
    session$setInputs(validate_run = 2)
    first <- validation_run()
    testthat::expect_equal(first$status, "running")
    testthat::expect_match(output$validation_controls$html, "cancel_validation", fixed = TRUE)
    testthat::expect_match(output$validation_controls$html, "spinner-border", fixed = TRUE)
    testthat::expect_false(grepl('id="validate_run"', output$validation_controls$html,
      fixed = TRUE
    ))
    testthat::expect_false(grepl("Cancel", output$project_navigation$html, fixed = TRUE))
    session$setInputs(validate_run = 3)
    testthat::expect_identical(validation_run(), first)
    session$setInputs(cancel_validation = 1)
    testthat::expect_equal(first$status, "cancelled")
    testthat::expect_false(first$process$is_alive())
    testthat::expect_match(output$validation_controls$html, "Validate project", fixed = TRUE)
    testthat::expect_identical(validation_report_bytes(first$report_path), previous)
    testthat::expect_match(output$validation_results$html, "earlier", fixed = TRUE)
    testthat::expect_match(output$validation_results$html, "same", fixed = TRUE)
    testthat::expect_identical(current_report()$report, initial$report)
    session$setInputs(project_1_assessment = "assessment_2")
    session$setInputs(validate_run = 4)
    retained$run <- validation_run()
    testthat::expect_equal(retained$run$assessment, "same")
    session$close()
  })
  testthat::expect_false(retained$run$process$is_alive())
  testthat::expect_false(file.exists(retained$run$pending_path))
  testthat::expect_true(file.exists(retained$run$report_path))
})

testthat::test_that("assessment updates preserve overview evidence and survive a new session", {
  root <- withr::local_tempdir()
  for (name in c("assessment", "second")) {
    dir.create(file.path(root, "example", name, "inputs"), recursive = TRUE)
  }
  dir.create(file.path(root, "other", "assessment", "inputs"), recursive = TRUE)
  backend_path <- local_validation_backend("invalid")
  saved <- new.env()
  shiny::testServer(app_server, {
    shiny::shinyOptions(golem_options = list(openvqa_dir = backend_path, projects_dir = root))
    session$setInputs(project_1 = 1)
    session$setInputs(validate_run = 1)
    initial <- validation_run()
    finish_server_validation(session, initial)
    saved$second <- initial$report$validation$assessments[[2]]
    writeLines("success", file.path(backend_path, "mode"))
    session$setInputs(project_1_assessment = "assessment_1")
    session$setInputs(validate_run = 2)
    update <- validation_run()
    finish_server_validation(session, update)
    testthat::expect_equal(update$status, "success")
    testthat::expect_equal(current_report()$report$report_type, "collection")
    testthat::expect_identical(current_report()$report$validation$assessments[[2]], saved$second)
    testthat::expect_match(output$validation_results$html, "Schema · completed", fixed = TRUE)
    session$setInputs(project_overview = 1)
    testthat::expect_match(output$validation_overview$html, "assessment", fixed = TRUE)
    testthat::expect_match(output$validation_overview$html, "second", fixed = TRUE)
    testthat::expect_match(output$validation_overview$html, "Invalid data", fixed = TRUE)
    download <- output$validation_report
    testthat::expect_length(jsonlite::read_json(download)$validation$assessments, 2L)
    session$setInputs(project_2 = 1)
    testthat::expect_null(current_report()$report)
    testthat::expect_match(output$validation_results$html, "No saved validation report",
      fixed = TRUE
    )
    session$close()
  })
  shiny::testServer(app_server, {
    shiny::shinyOptions(golem_options = list(openvqa_dir = backend_path, projects_dir = root))
    session$flushReact()
    testthat::expect_match(output$project_1_validation$html, "Invalid data", fixed = TRUE)
    session$setInputs(project_1 = 1)
    testthat::expect_identical(current_report()$report$validation$assessments[[2]], saved$second)
    testthat::expect_match(output$validation_results$html, "second", fixed = TRUE)
  })
})

testthat::test_that("projects and assessments without reports have a friendly empty state", {
  root <- local_project_collection()
  shiny::testServer(app_server, {
    shiny::shinyOptions(golem_options = list(projects_dir = root))
    session$setInputs(project_1 = 1)
    testthat::expect_match(output$validation_overview$html, "No saved validation report",
      fixed = TRUE
    )
    testthat::expect_match(output$validation_overview$html, "Not validated yet", fixed = TRUE)
    testthat::expect_match(output$validation_overview$html, "accordion-button collapsed",
      fixed = TRUE
    )
    session$setInputs(project_1_assessment = "assessment_2")
    testthat::expect_match(output$validation_overview$html, "Not validated yet", fixed = TRUE)
    testthat::expect_false(grepl("accordion-button", output$validation_overview$html, fixed = TRUE))
  })
})

testthat::test_that("an unavailable backend schema displays a friendly compatibility message", {
  root <- local_project_collection()
  backend_path <- local_validation_backend()
  shiny::testServer(app_server, {
    shiny::shinyOptions(golem_options = list(openvqa_dir = backend_path, projects_dir = root))
    session$setInputs(project_1 = 1)
    session$setInputs(validate_run = 1)
    run <- validation_run()
    finish_server_validation(session, run)
    previous <- validation_report_bytes(run$report_path)
    unlink(file.path(backend_path, "schema", "run-report.schema.json"))
    validation_refresh(validation_refresh() + 1L)
    session$flushReact()
    testthat::expect_match(output$validation_overview$html, "OpenVQA report schema is unavailable",
      fixed = TRUE
    )
    testthat::expect_match(output$validation_results$html, "Saved reports are retained",
      fixed = TRUE
    )
    session$setInputs(validate_run = 2)
    testthat::expect_identical(validation_report_bytes(run$report_path), previous)
    testthat::expect_identical(validation_run(), run)
  })
})
