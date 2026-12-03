local_validation_project <- function(envir = parent.frame()) {
  root <- withr::local_tempdir(pattern = "project with spaces-", .local_envir = envir)
  dir.create(file.path(root, "assessment", "inputs"), recursive = TRUE)
  writeLines("original bytes", file.path(root, "assessment", "inputs", "source.csv"))
  list(name = "example", path = normalizePath(root, winslash = "/"))
}
