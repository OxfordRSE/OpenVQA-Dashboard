#' Reject report contracts until their reader and rendering support has been tested.
#' @param version Declared report format version, independent of package releases.
#' @param source Human-readable source of the version for compatibility errors.
#' @return NULL invisibly; stops on missing or unsupported versions.
#' @noRd
check_validation_version <- function(version, source = "report") {
  supported <- "0.1"
  if (!is.character(version) || length(version) != 1L || is.na(version) ||
    !version %in% supported) {
    stop(paste0(
      "Unsupported ", source, " version. This dashboard supports report formats: ",
      paste(supported, collapse = ", "),
      ". Use a compatible OpenVQA checkout or update the dashboard. Saved reports are retained."
    ), call. = FALSE)
  }
  invisible(NULL)
}

#' Locate OpenVQA's schema and check the contracts used by runs and collections.
#' @param backend Configured OpenVQA checkout directory.
#' @return Absolute schema filename; stops before execution if unavailable or incompatible.
#' @noRd
validation_schema <- function(backend) {
  path <- if (is.character(backend) && length(backend) == 1L && !is.na(backend)) {
    file.path(backend, "schema", "run-report.schema.json")
  } else {
    ""
  }
  if (!file.exists(path) || dir.exists(path) || file.access(path, 4L) != 0L) {
    stop(paste(
      "OpenVQA report schema is unavailable. Configure an accessible OpenVQA checkout",
      "containing schema/run-report.schema.json. Saved reports are retained."
    ), call. = FALSE)
  }
  schema <- tryCatch(jsonlite::read_json(path), error = function(error) {
    stop("OpenVQA report schema is not valid JSON. Saved reports are retained.", call. = FALSE)
  })
  # These declarations are part of the supported 0.1 schema layout, not its display title.
  for (definition in c("commonReport", "collectionReport")) {
    version <- tryCatch(schema$definitions[[definition]]$properties$report_version$const,
      error = function(error) NULL
    )
    check_validation_version(version, "OpenVQA schema")
  }
  tryCatch(jsonvalidate::json_validator(path, engine = "ajv", strict = TRUE),
    error = function(error) {
      stop(paste("OpenVQA report schema is invalid.", conditionMessage(error)), call. = FALSE)
    }
  )
  normalizePath(path, winslash = "/", mustWork = TRUE)
}

validation_report_path <- function(project_path) file.path(project_path, "validation-report.json")

#' Return assessment reports keyed by name, including an empty list before validation.
#' @param report A run/collection, or NULL when no report exists.
#' @return A named list, never NULL.
#' @noRd
validation_assessments <- function(report) {
  children <- report$validation$assessments
  if (is.null(children)) {
    return(list())
  }
  stats::setNames(
    children,
    vapply(children, function(child) child$scope$assessment, character(1))
  )
}

#' Read report bytes without following links or accepting a directory as a report.
#' @param path Report filename.
#' @return Raw bytes, or NULL for a missing report. Stops on an unsafe/unreadable path.
#' @noRd
validation_report_bytes <- function(path) {
  link <- Sys.readlink(path)
  if ((!is.na(link) && nzchar(link)) || dir.exists(path)) {
    stop("Report path must be a regular file, not a directory or symbolic link.", call. = FALSE)
  }
  if (!file.exists(path)) {
    return(NULL)
  }
  readBin(path, "raw", n = file.info(path)$size)
}

#' Read supported stored evidence, including collections of independently run assessments.
#' @param path Report filename.
#' @param project_path Canonical source project directory.
#' @param backend Configured OpenVQA checkout supplying the authoritative schema.
#' @return Schema-checked run/collection, or NULL when missing. Stops on incompatible evidence.
#' @noRd
read_validation_report <- function(path, project_path, backend) {
  bytes <- validation_report_bytes(path)
  if (is.null(bytes)) {
    return(NULL)
  }
  report <- jsonlite::fromJSON(rawToChar(bytes), simplifyVector = FALSE)
  version <- if (is.list(report)) report$report_version else NULL
  check_validation_version(version)
  schema <- validation_schema(backend)
  tryCatch(jsonvalidate::json_validate(rawToChar(bytes), schema,
    engine = "ajv", error = TRUE, strict = TRUE
  ), error = function(error) {
    stop(paste(
      "Report validation failed against the configured OpenVQA schema; saved reports are retained.",
      conditionMessage(error)
    ), call. = FALSE)
  })
  if (!identical(report$operation, "validate") ||
    !report$report_type %in% c("run", "collection") ||
    !identical(report$scope$data_root, project_path)) {
    stop("Validation report does not match this project scope.", call. = FALSE)
  }
  children <- report$validation$assessments
  child_names <- vapply(
    children,
    function(child) child$scope$assessment,
    character(1)
  )
  if (anyDuplicated(child_names) || any(vapply(children, function(child) {
    !identical(child$scope$data_root, project_path)
  }, logical(1)))) {
    stop("Validation report has conflicting assessment scopes.", call. = FALSE)
  }
  if (report$report_type == "run") {
    selected <- unlist(report$scope$assessments, use.names = FALSE)
    if (any(!child_names %in% selected) ||
      (report$outcome != "execution_error" && !identical(child_names, selected))) {
      stop("Validation report assessment coverage is inconsistent.", call. = FALSE)
    }
  }
  report
}
