testthat::test_that("the homepage uses a bslib sidebar with source and version information", {
  html <- as.character(app_ui(NULL))
  for (tab in c("Overview", "Inputs", "Validation", "Analysis", "Results", "Figures", "Activity")) {
    testthat::expect_match(html, paste0('data-value="', tab, '"'), fixed = TRUE)
  }
  testthat::expect_equal(lengths(regmatches(html, gregexpr('id="validation_controls"', html))), 1L)
  ui <- app_ui(NULL)
  panels <- htmltools::tagQuery(ui)$find(".tab-pane")$selectedTags()
  panel <- function(value) {
    shiny::tagList(Filter(function(tag) {
      identical(tag$attribs[["data-value"]], value)
    }, panels))
  }
  validation_controls <- htmltools::tagQuery(panel("Validation"))$
    find("#validation_controls")$selectedTags()
  testthat::expect_length(validation_controls, 1L)
  testthat::expect_match(html, 'id="project_settings_control"', fixed = TRUE)
  for (tab in c("Analysis", "Results", "Figures")) {
    testthat::expect_match(as.character(panel(tab)), "future update", fixed = TRUE)
  }

  testthat::expect_match(html, "bslib-page-sidebar", fixed = TRUE)
  testthat::expect_match(html, "Project source", fixed = TRUE)
  testthat::expect_match(html, 'id="projects_source"', fixed = TRUE)
  testthat::expect_match(html, paste0("R: v", getRversion()), fixed = TRUE)
  testthat::expect_match(html, "Dashboard: v", fixed = TRUE)
  testthat::expect_match(html, 'data-open-mobile="closed"', fixed = TRUE)
  testthat::expect_match(html, 'id="project_navigation"', fixed = TRUE)
  testthat::expect_match(html, 'id="project_view"', fixed = TRUE)
  testthat::expect_match(html, 'data-value="assessments"', fixed = TRUE)
  testthat::expect_match(html, 'id="assessment_title"', fixed = TRUE)
})

testthat::test_that("project cards use bslib layout and labelled buttons with catalogue IDs", {
  catalogue <- discover_projects(local_project_collection())
  html <- as.character(project_cards(catalogue$projects))
  testthat::expect_match(html, "bslib-grid", fixed = TRUE)
  testthat::expect_match(html, "project-card", fixed = TRUE)
  testthat::expect_match(html, 'id="project_1"', fixed = TRUE)
  testthat::expect_match(html, 'id="project_2"', fixed = TRUE)
  testthat::expect_match(html, "action-button", fixed = TRUE)
  testthat::expect_match(html, "bg-secondary-subtle text-secondary-emphasis", fixed = TRUE)
  testthat::expect_match(html, "list-group-item list-group-item-action", fixed = TRUE)
  testthat::expect_match(html, 'role="heading" aria-level="3"', fixed = TRUE)
  testthat::expect_match(html, "focus-ring focus-ring-primary", fixed = TRUE)
  testthat::expect_match(html, 'type="button"', fixed = TRUE)
  testthat::expect_match(html, "Select project a_project with 2 assessments", fixed = TRUE)
  testthat::expect_match(html, "Select project z_project with 1 assessment", fixed = TRUE)
  testthat::expect_false(grepl(catalogue$path, html, fixed = TRUE))
  testthat::expect_null(project_cards(list()))
})

testthat::test_that("project names are escaped and never interpolated into click handlers", {
  projects <- list(project_1 = list(
    name = "A very long project name <script>alert('name')</script>",
    assessments = list(assessment_1 = list())
  ))
  html <- as.character(project_cards(projects))
  testthat::expect_match(html, "&lt;script&gt;", fixed = TRUE)
  testthat::expect_false(grepl("<script>alert", html, fixed = TRUE))
  testthat::expect_false(grepl("onclick=", html, fixed = TRUE))
})

testthat::test_that("two projects with two and four assessments produce two project cards", {
  root <- withr::local_tempdir()
  counts <- c("vqa-demo1-min" = 2L, "vqa-demo2-min" = 4L)
  for (project in names(counts)) {
    for (assessment in seq_len(counts[[project]])) {
      dir.create(file.path(root, project, paste0("assessment_", assessment), "inputs"),
        recursive = TRUE
      )
    }
  }
  catalogue <- discover_projects(root)
  html <- as.character(project_cards(catalogue$projects))
  testthat::expect_length(catalogue$projects, 2L)
  testthat::expect_match(html, "Select project vqa-demo1-min with 2 assessments", fixed = TRUE)
  testthat::expect_match(html, "Select project vqa-demo2-min with 4 assessments", fixed = TRUE)
  testthat::expect_length(gregexpr('aria-label="Select project ', html, fixed = TRUE)[[1]], 2L)
})

testthat::test_that("diagnostic components escape messages and preserve table geometry", {
  report <- jsonlite::read_json(testthat::test_path("fixtures", "run-reports", "success.json"))
  child <- report$validation$assessments[[1]]
  check <- child$validation$stages[[1]]$checks[[1]]
  check$severity <- "warning"
  check$message <- "<warning detail>"
  child$validation$stages[[1]]$checks <- list(check)
  html <- as.character(shiny::tagList(
    validation_issues_ui(child), validation_checks_ui(list(check))
  ))
  testthat::expect_match(html, "Warnings and errors", fixed = TRUE)
  testthat::expect_match(html, "&lt;warning detail&gt;", fixed = TRUE)
  testthat::expect_match(html, 'class="table-warning"', fixed = TRUE)
  testthat::expect_match(html, "table-layout: fixed", fixed = TRUE)
  testthat::expect_match(html, "<colgroup>", fixed = TRUE)
  check$status <- "fail"
  check$severity <- "error"
  testthat::expect_match(as.character(validation_checks_ui(list(check))),
    'class="table-danger"',
    fixed = TRUE
  )
  testthat::expect_match(as.character(validation_indicator("not_validated")), "Not validated")
  testthat::expect_match(as.character(validation_indicator("invalid_data")), "text-danger")
})

testthat::test_that("validation diagnostics are explicit and check rows carry semantic colours", {
  report <- jsonlite::read_json(testthat::test_path("fixtures", "run-reports", "success.json"))
  child <- report$validation$assessments[[1]]
  check <- child$validation$stages[[1]]$checks[[1]]
  check$severity <- "warning"
  check$message <- "<warning detail>"
  child$validation$stages[[1]]$checks <- list(check)
  report$validation$assessments[[1]] <- child
  html <- as.character(validation_report_ui(report, "assessment"))
  testthat::expect_match(html, "Warnings and errors", fixed = TRUE)
  testthat::expect_match(html, "Warning: ", fixed = TRUE)
  testthat::expect_match(html, "&lt;warning detail&gt;", fixed = TRUE)
  testthat::expect_match(html, 'class="table-warning"', fixed = TRUE)
  testthat::expect_false(grepl('data-value="assessment"', html, fixed = TRUE))
  project_html <- as.character(validation_report_ui(report))
  testthat::expect_match(project_html, 'data-value="assessment"', fixed = TRUE)
  testthat::expect_match(html, "table-layout: fixed", fixed = TRUE)
  testthat::expect_match(html, "<colgroup>", fixed = TRUE)
  check$status <- "fail"
  check$severity <- "error"
  testthat::expect_match(as.character(validation_checks_ui(list(check))),
    'class="table-danger"',
    fixed = TRUE
  )
})

testthat::test_that("project cards expose validation status and reserved analysis status", {
  html <- as.character(project_cards(discover_projects(local_project_collection())$projects))
  testthat::expect_match(html, 'id="project_1_validation"', fixed = TRUE)
  testthat::expect_match(html, 'aria-describedby="project_1_validation"', fixed = TRUE)
  testthat::expect_match(html, "Analysis: Not available", fixed = TRUE)
})
