testthat::test_that("data controls download originals and require Apply before replacement", {
  project <- local_validation_project()
  assessment <- list(name = "assessment", path = file.path(project$path, "assessment"))
  original <- file.path(assessment$path, "inputs", "source.csv")
  busy <- shiny::reactiveVal(FALSE)
  applied <- new.env()
  applied$count <- 0L
  shiny::testServer(data_server, args = list(
    scope = function() list(project = project, assessment = assessment, key = "test"),
    busy = busy,
    refresh_validation = function() applied$count <- applied$count + 1L
  ), {
    session$flushReact()
    testthat::expect_match(output$files$html, "source.csv", fixed = TRUE)
    testthat::expect_null(output$download_button)
    session$setInputs(file = names(inventory()$files)[1])
    testthat::expect_null(input$download_files)
    testthat::expect_null(output$download_button)
    session$setInputs(download_files = names(inventory()$files)[1])
    testthat::expect_equal(readLines(output$download), "original bytes")
  })
})

testthat::test_that("empty directories still render a usable Inputs tab", {
  project <- local_validation_project()
  assessment <- list(name = "assessment", path = file.path(project$path, "assessment"))
  unlink(file.path(assessment$path, "inputs", "source.csv"))
  shiny::testServer(data_server, args = list(
    scope = function() list(project = project, assessment = assessment, key = "test"),
    busy = shiny::reactive(FALSE), refresh_validation = function() NULL
  ), {
    session$flushReact()
    testthat::expect_match(output$files$html, "This inputs directory is empty", fixed = TRUE)
    testthat::expect_match(output$browser$html, "Download", fixed = TRUE)
  })
})

testthat::test_that("project data requires an assessment and restricts browsing to its inputs", {
  project <- local_validation_project()
  other <- file.path(project$path, "other", "inputs")
  dir.create(other, recursive = TRUE)
  writeLines(c("other", "private"), file.path(other, "other.csv"))
  writeLines("project settings", file.path(project$path, "params.yaml"))
  project$assessments <- list(
    first = list(name = "assessment", path = file.path(project$path, "assessment")),
    second = list(name = "other", path = dirname(other))
  )
  writeLines(
    c("<header>,b", "1,2", "3,4"),
    file.path(project$path, "assessment", "inputs", "source.csv")
  )
  shiny::testServer(data_server, args = list(
    scope = function() list(project = project, assessment = NULL, key = "test"),
    busy = shiny::reactive(FALSE), refresh_validation = function() NULL
  ), {
    session$flushReact()
    testthat::expect_match(output$files$html, "Choose an assessment", fixed = TRUE)
    session$setInputs(assessment = "first")
    testthat::expect_equal(basename(inventory()$root), "inputs")
    testthat::expect_equal(length(inventory()$files), 1L)
    testthat::expect_false(grepl("params.yaml", output$files$html, fixed = TRUE))
    id <- names(inventory()$files)[1]
    session$setInputs(file = id)
    testthat::expect_match(output$preview$html, "Rows: 2 · Columns: 2", fixed = TRUE)
    testthat::expect_match(output$preview$html, "&lt;header&gt;", fixed = TRUE)
    session$setInputs(assessment = "second")
    testthat::expect_false(id %in% names(inventory()$files))
    testthat::expect_null(output$preview)
    testthat::expect_match(output$files$html, "other.csv", fixed = TRUE)
    session$setInputs(assessment = "../../outside")
    testthat::expect_match(output$files$html, "Choose an assessment", fixed = TRUE)
  })
})
