# CLI fixture independent of OpenVQA; jsonlite is supplied by the test backend startup.
args <- commandArgs(trailingOnly = TRUE)
value <- function(flag) args[match(flag, args) + 1L]
root <- value("--project-root")
destination <- value("--report")
mode <- readLines("mode", warn = FALSE)
cat("backend startup:", Sys.getenv("OPENVQA_FIXTURE_STARTUP"), "\n")
cat("backend library:", Sys.getenv("R_LIBS_USER"), "\n")
cat("source root:", root, "\n")
cat("validator stderr\n", file = stderr())
if (mode == "slow") Sys.sleep(30)
if (mode == "missing") quit(status = 2L)
if (mode == "malformed") {
  writeLines('{"report_version":', destination)
  quit(status = 2L)
}
previous <- if (file.exists(destination)) jsonlite::read_json(destination) else NULL
if (!is.null(previous) && !any(c("--overwrite", "--update-report") %in% args)) quit(status = 2L)
template <- if (mode %in% c("invalid", "error")) mode else "success"
report <- jsonlite::read_json(paste0("report-", template, ".json"))
report$scope$data_root <- root
report$run_id <- paste0("fixture-", Sys.getpid())
names <- if ("--assessment" %in% args) {
  value("--assessment")
} else {
  setdiff(basename(list.dirs(root, full.names = TRUE, recursive = FALSE)), "raw")
}
report$scope$assessments <- as.list(names)
if ("--assessment" %in% args) {
  report$scope$type <- "assessment"
  report$scope$requested_assessment <- value("--assessment")
}
if (length(report$validation$assessments)) {
  template <- report$validation$assessments[[1]]
  report$validation$assessments <- lapply(names, function(name) {
    child <- template
    child$scope$data_root <- root
    child$scope$assessment <- name
    child$run_id <- paste(report$run_id, name, sep = "-")
    files <- sort(
      list.files(file.path(root, name, "inputs"),
        pattern = "[.]csv$", full.names = TRUE
      ),
      method = "radix"
    )
    child$validation$inputs$files <- lapply(files, function(file) {
      list(
        path = paste0("inputs/", basename(file)), hash = unname(tools::md5sum(file)),
        modified_at = NULL
      )
    })
    child
  })
}
if ("--update-report" %in% args) {
  stopifnot(!is.null(previous), length(report$validation$assessments) == 1L)
  children <- previous$validation$assessments
  selected <- report$validation$assessments[[1]]
  position <- match(
    selected$scope$assessment,
    vapply(children, function(child) child$scope$assessment, character(1))
  )
  if (is.na(position)) position <- length(children) + 1L
  children[[position]] <- selected
  report <- list(
    report_version = "0.1", report_type = "collection", operation = "validate",
    scope = list(data_root = root), updated_at = report$ended_at,
    validation = list(assessments = children), settings = report$settings
  )
}
if (mode == "unsupported") report$report_version <- "0.2"
if (mode == "partial") {
  report$validation$assessments[[1]]$validation$stages[[1]]$checks[[1]]$check_id <- NULL
}
if (mode == "wrong_scope") report$scope$data_root <- "/another/project"
if (mode == "changed_others") report$validation$assessments <- report$validation$assessments[1]
jsonlite::write_json(report, destination, auto_unbox = TRUE, null = "null", pretty = TRUE)
if (mode == "written_then_wait") {
  cat("Pending report written.\n")
  Sys.sleep(30)
}
quit(status = switch(mode,
  invalid = 1L,
  error = 2L,
  mismatch = 2L,
  0L
))
