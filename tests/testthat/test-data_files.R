testthat::test_that("directory trees list original files without following links", {
  project <- local_validation_project()
  dir.create(file.path(project$path, "assessment", "results"))
  writeLines("<example>", file.path(project$path, "assessment", "results", "table.csv"))
  tree <- data_inventory(project$path, "scope")
  testthat::expect_length(tree$files, 2L)
  testthat::expect_match(as.character(data_tree_ui(tree$nodes)), "<details", fixed = TRUE)
  id <- names(tree$files)[1]
  testthat::expect_true(file.exists(resolve_data_file(tree, id)))
  selected_html <- as.character(data_tree_ui(tree$nodes, selected = id))
  testthat::expect_match(selected_html, "list-group list-unstyled", fixed = TRUE)
  testthat::expect_match(selected_html, 'aria-pressed="true"', fixed = TRUE)
  testthat::expect_error(resolve_data_file(tree, "../../outside"), "Select a file")
  bounded <- data_inventory(project$path, "scope", limit = 2L)
  testthat::expect_true(bounded$truncated)
  external <- withr::local_tempdir()
  writeLines("secret", file.path(external, "outside.csv"))
  local_directory_link(external, file.path(project$path, "linked"))
  tree <- data_inventory(project$path, "scope")
  testthat::expect_length(tree$files, 2L)
  testthat::expect_match(as.character(data_tree_ui(tree$nodes)), "(link)", fixed = TRUE)
  id <- names(tree$files)[1]
  unlink(tree$files[[id]]$path)
  testthat::expect_error(resolve_data_file(tree, id))
})

testthat::test_that("CSV previews preserve headers count records and only return ten rows", {
  root <- withr::local_tempdir()
  path <- file.path(root, "preview.csv")
  writeLines(c("x,y", rep("1,2", 15)), path)
  preview <- input_preview(path)
  testthat::expect_equal(preview$rows, 15L)
  testthat::expect_equal(preview$columns, 2L)
  testthat::expect_equal(nrow(preview$data), 10L)
  writeLines(c("x,y", '"two', 'lines",2'), path)
  testthat::expect_equal(input_preview(path)$rows, 1L)
  writeLines("x,y", path)
  testthat::expect_equal(input_preview(path)$rows, 0L)
  writeLines(c("x,y", "1,2,3"), path)
  testthat::expect_error(input_preview(path), "inconsistent|header")
  testthat::expect_error(input_preview(file.path(root, "params.yaml")), "CSV files")
  writeLines(paste(rep("x", 10 * 1024^2 + 1L), collapse = ""), path)
  testthat::expect_error(input_preview(path), "10 MB")
})

testthat::test_that("multi-file downloads preserve relative paths and original bytes", {
  project <- local_validation_project()
  root <- file.path(project$path, "assessment", "inputs")
  dir.create(file.path(root, "nested"))
  writeLines("second original", file.path(root, "nested", "source.csv"))
  tree <- data_inventory(root, "download")
  archive <- withr::local_tempfile(fileext = ".tar.gz")
  previous <- getwd()
  prepare_input_download(tree, names(tree$files), archive)
  testthat::expect_identical(getwd(), previous)
  testthat::expect_setequal(
    utils::untar(archive, list = TRUE),
    c("nested/source.csv", "source.csv")
  )
  extracted <- withr::local_tempdir()
  utils::untar(archive, exdir = extracted, tar = "internal")
  testthat::expect_equal(readLines(file.path(extracted, "source.csv")), "original bytes")
  testthat::expect_equal(readLines(file.path(extracted, "nested", "source.csv")), "second original")
  testthat::expect_error(prepare_input_download(tree, "../../outside", archive), "Select a file")
})

testthat::test_that("CSV uploads are staged and only explicit apply changes the input", {
  project <- local_validation_project()
  assessment <- file.path(project$path, "assessment")
  original <- file.path(assessment, "inputs", "source.csv")
  upload <- local_csv_upload("source.csv", c("x,y", "1,2"))
  staged <- stage_input_upload(upload, assessment)
  withr::defer(unlink(staged$staged))
  testthat::expect_equal(staged$rows, 1L)
  testthat::expect_equal(staged$columns, 2L)
  testthat::expect_equal(readLines(original), "original bytes")
  apply_input_upload(staged)
  testthat::expect_equal(readLines(original), c("x,y", "1,2"))
  testthat::expect_equal(list.files(dirname(original), all.files = TRUE, no.. = TRUE), "source.csv")
  added <- stage_input_upload(local_csv_upload("additional.csv", c("x", "3")), assessment)
  withr::defer(unlink(added$staged))
  apply_input_upload(added)
  testthat::expect_equal(readLines(added$destination), c("x", "3"))
})

testthat::test_that("invalid CSVs unsafe names and concurrent replacements preserve source data", {
  project <- local_validation_project()
  assessment <- file.path(project$path, "assessment")
  original <- file.path(assessment, "inputs", "source.csv")
  for (name in c("../escape.csv", "source.R", "UPPER.CSV")) {
    testthat::expect_error(stage_input_upload(local_csv_upload(name, c("x", "1")), assessment))
  }
  for (lines in list(c("x,y", "1,2,3"), c("x,x", "1,2"), c(",y", "1,2"))) {
    testthat::expect_error(stage_input_upload(local_csv_upload("source.csv", lines), assessment))
  }
  staged <- stage_input_upload(local_csv_upload("source.csv", c("x", "1")), assessment)
  withr::defer(unlink(staged$staged))
  writeLines("changed outside dashboard", original)
  testthat::expect_error(apply_input_upload(staged), "changed since")
  testthat::expect_equal(readLines(original), "changed outside dashboard")
  staged <- stage_input_upload(local_csv_upload("source.csv", c("x", "1")), assessment)
  withr::defer(unlink(staged$staged))
  writeLines("another writer", paste0(original, ".upload.lock"))
  testthat::expect_error(apply_input_upload(staged), "being updated")
  testthat::expect_equal(readLines(original), "changed outside dashboard")
})

testthat::test_that("multi-file staging rejects duplicate names and malformed selections", {
  project <- local_validation_project()
  assessment <- file.path(project$path, "assessment")
  valid <- local_csv_upload("source.csv", c("x", "1"))
  invalid <- local_csv_upload("invalid.csv", c("x,y", "1,2,3"))
  testthat::expect_error(stage_input_uploads(rbind(valid, invalid), assessment))
  testthat::expect_error(stage_input_uploads(rbind(valid, valid), assessment), "distinct")
  testthat::expect_equal(readLines(file.path(assessment, "inputs", "source.csv")), "original bytes")
})

testthat::test_that("changed CSV bytes additions and removals invalidate passing evidence", {
  project <- local_validation_project()
  path <- file.path(project$path, "assessment", "inputs", "source.csv")
  report <- jsonlite::read_json(testthat::test_path("fixtures", "run-reports", "success.json"))
  child <- report$validation$assessments[[1]]
  child$validation$inputs$files <- list(list(
    path = "inputs/source.csv",
    hash = unname(tools::md5sum(path)), modified_at = NULL
  ))
  report$validation$assessments[[1]] <- child
  testthat::expect_false(validation_inputs_changed(child, dirname(dirname(path))))
  testthat::expect_equal(validation_status(report, "assessment", project$path), "success")
  staged <- stage_input_upload(
    local_csv_upload("source.csv", c("x", "1")),
    file.path(project$path, "assessment")
  )
  withr::defer(unlink(staged$staged))
  apply_input_upload(staged)
  testthat::expect_true(validation_inputs_changed(child, dirname(dirname(path))))
  testthat::expect_equal(validation_status(report, "assessment", project$path), "changed")
  unlink(path)
  testthat::expect_true(validation_inputs_changed(child, dirname(dirname(path))))
})
