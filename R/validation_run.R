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
  # Base Sys.readlink() cannot identify Windows file symlinks.
  if (fs::is_link(path) || dir.exists(path)) {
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

#' Validate source inputs asynchronously, staging only pending JSON beside the saved report.
#' @param backend Backend checkout path.
#' @param project Resolved catalogue project, rechecked by the caller.
#' @param assessment Assessment name or NULL for the whole project.
#' @return Session-owned run environment. Inputs are never copied. Existing JSON stays
#'   available until a checked replacement is ready, including throughout cancellation.
#' @noRd
start_validation_run <- function(backend, project, assessment = NULL) {
  status <- local_backend_status(backend)
  if (status$status != "ok") stop(status$message, call. = FALSE)
  validation_schema(backend)
  run <- new.env(parent = emptyenv())
  run$backend <- readable_directory(backend)
  run$project <- project$name
  run$source <- readable_directory(project$path)
  run$assessment <- assessment
  run$report_path <- validation_report_path(run$source)
  run$previous_bytes <- validation_report_bytes(run$report_path)
  run$previous_report <- tryCatch(read_validation_report(run$report_path, run$source, run$backend),
    error = function(error) NULL
  )
  run$pending_path <- tempfile(".validation-report-", tmpdir = run$source, fileext = ".json")
  ready <- FALSE
  on.exit(if (!ready) cleanup_validation_run(run), add = TRUE)
  run$update <- !is.null(assessment) && !is.null(run$previous_bytes)
  if (run$update && is.null(run$previous_report)) {
    stop("Saved report cannot be updated. Run project validation to replace it.", call. = FALSE)
  }
  if (!is.null(run$previous_bytes)) writeBin(run$previous_bytes, run$pending_path)
  run$stdout <- run$stderr <- ""
  run$report <- NULL
  run$exit_status <- NULL
  run$status <- "running"
  run$message <- "Validating"
  args <- c("validate.R", "--project-root", run$source, "--report", run$pending_path)
  if (!is.null(assessment)) args <- c(args, "--assessment", assessment)
  if (run$update) {
    args <- c(args, "--update-report")
  } else if (!is.null(run$previous_bytes)) {
    args <- c(args, "--overwrite")
  }
  # Let the backend's startup files activate its own library, not the dashboard library.
  env <- Sys.getenv()
  env <- env[!names(env) %in% c(
    "R_LIBS", "R_LIBS_USER", "R_LIBS_SITE", "R_PROFILE_USER", "R_ENVIRON_USER", "RV_CONFIG_FILE"
  )]
  run$process <- processx::process$new(
    file.path(R.home("bin"), "Rscript"), args,
    wd = run$backend, env = env, stdout = "|", stderr = "|", cleanup_tree = TRUE
  )
  ready <- TRUE
  run
}

#' Check this invocation without assigning a project verdict to a stored collection.
#' @param run Completed child process and its saved pre-run evidence.
#' @return Checked pending report. Stops if the CLI left stale or inconsistent evidence.
#' @noRd
read_validation_result <- function(run) {
  if (is.null(validation_report_bytes(run$pending_path))) {
    stop("Validation report is missing.", call. = FALSE)
  }
  if (identical(validation_report_bytes(run$pending_path), run$previous_bytes)) {
    stop("Validator did not produce a new report.", call. = FALSE)
  }
  report <- read_validation_report(run$pending_path, run$source, run$backend)
  if (run$update) {
    if (report$report_type != "collection") stop("Expected an updated assessment collection.")
    children <- report$validation$assessments
    selected <- Filter(function(child) identical(child$scope$assessment, run$assessment), children)
    other <- function(items) {
      Filter(function(child) {
        !identical(child$scope$assessment, run$assessment)
      }, items)
    }
    if (length(selected) != 1L || !identical(
      other(children),
      other(run$previous_report$validation$assessments)
    )) {
      stop("Assessment update changed other assessment reports.", call. = FALSE)
    }
    outcome <- selected[[1]]$outcome
  } else {
    if (report$report_type != "run" ||
      !identical(report$scope$requested_assessment, run$assessment) ||
      !identical(report$scope$type, if (is.null(run$assessment)) "project" else "assessment")) {
      stop("Validation report does not match the requested run scope.", call. = FALSE)
    }
    outcome <- report$outcome
  }
  if (!identical(
    run$exit_status,
    c(success = 0L, invalid_data = 1L, execution_error = 2L)[[outcome]]
  )) {
    stop("Process exit status disagrees with the validation report.", call. = FALSE)
  }
  attr(report, "invocation_outcome") <- outcome
  report
}

#' Publish checked JSON without replacing a concurrent writer's report.
#' @param run Completed run with a pending JSON file in the source project.
#' @return NULL invisibly; publication failures retain the previous saved report.
#' @noRd
publish_validation_report <- function(run) {
  # Share OpenVQA's short publication lock so external CLI writers cannot race the rename.
  marker <- tempfile(".validation-lock-", tmpdir = run$source)
  lock <- paste0(run$report_path, ".lock")
  on.exit(unlink(marker), add = TRUE)
  writeLines(basename(run$pending_path), marker)
  if (!isTRUE(suppressWarnings(file.link(marker, lock)))) stop("Saved report is locked.")
  on.exit(unlink(lock), add = TRUE)
  if (!identical(validation_report_bytes(run$report_path), run$previous_bytes)) {
    stop("Saved report changed during validation; the newer report was retained.", call. = FALSE)
  }
  published <- if (is.null(run$previous_bytes)) {
    file.link(run$pending_path, run$report_path)
  } else {
    file.rename(run$pending_path, run$report_path)
  }
  if (!isTRUE(published)) stop("Could not save the validation report.", call. = FALSE)
  unlink(run$pending_path)
  invisible(NULL)
}

#' Drain output and accept only a completed, checked report without blocking Shiny.
#' @param run Session-owned run environment.
#' @return The same run, with bounded log tails and final status when available.
#' @noRd
poll_validation_run <- function(run) {
  if (run$status != "running") {
    return(invisible(run))
  }
  tryCatch(
    {
      append_log <- function(old, new) {
        log <- paste0(old, new)
        substr(log, max(1L, nchar(log) - 100000L + 1L), nchar(log))
      }
      drain <- function() {
        run$process$poll_io(0)
        run$stdout <- append_log(run$stdout, run$process$read_output())
        run$stderr <- append_log(run$stderr, run$process$read_error())
      }
      drain()
      if (run$process$is_alive()) {
        return(invisible(run))
      }
      drain()
      run$exit_status <- run$process$get_exit_status()
      report <- read_validation_result(run)
      publish_validation_report(run)
      run$status <- attr(report, "invocation_outcome")
      attr(report, "invocation_outcome") <- NULL
      run$report <- report
      run$message <- switch(run$status,
        success = "Validation complete",
        invalid_data = "Invalid data",
        execution_error = "Validation error"
      )
    },
    error = function(error) {
      if (run$process$is_alive()) run$process$kill_tree()
      run$status <- "execution_error"
      run$message <- conditionMessage(error)
      unlink(run$pending_path)
    }
  )
  invisible(run)
}

#' Cancel pending work while retaining source inputs and the previous saved JSON.
#' @param run Run environment, or NULL. Safe to call repeatedly and at session end.
#' @return NULL invisibly. Only pending JSON and its owned lock are removed.
#' @noRd
cleanup_validation_run <- function(run) {
  if (is.null(run)) {
    return(invisible(NULL))
  }
  if (!is.null(run$process) && run$process$is_alive()) {
    run$process$kill_tree()
    run$process$wait(timeout = 2000)
    if (run$process$is_alive()) stop("Could not stop validation process.")
  }
  if (identical(run$status, "running")) {
    run$status <- "cancelled"
    run$message <- "Validation cancelled; previous report retained."
    run$report <- run$previous_report
  }
  if (!is.null(run$pending_path)) {
    unlink(run$pending_path)
    # A forced stop can interrupt the backend's short publication critical section.
    lock <- paste0(run$pending_path, ".lock")
    if (file.exists(lock)) unlink(lock)
  }
  invisible(NULL)
}

#' Summarise stored outcomes without claiming freshness of current source files.
#' @param report A checked run/collection, or NULL.
#' @param assessments Expected assessment names, including any without saved evidence.
#' @param project_path Optional source project directory for CSV-byte comparisons.
#'   This does not fingerprint settings, validator code or runtime.
#' @return One status key for the requested scope; warnings remain non-blocking.
#' @noRd
validation_status <- function(report, assessments = NULL, project_path = NULL) {
  if (is.null(report)) {
    return("not_validated")
  }
  children <- validation_assessments(report)
  if (is.null(assessments)) assessments <- names(children)
  if (!is.null(report$error)) {
    return("execution_error")
  }
  if (!length(assessments)) {
    return("not_validated")
  }
  statuses <- vapply(assessments, function(name) {
    child <- children[[name]]
    if (is.null(child)) {
      return("not_validated")
    }
    if (child$outcome != "success") {
      return(child$outcome)
    }
    if (!is.null(project_path) && identical(basename(name), name) &&
      isTRUE(validation_inputs_changed(child, file.path(project_path, name)))) {
      return("changed")
    }
    warning <- any(vapply(child$validation$stages, function(stage) {
      any(vapply(stage$checks, function(check) identical(check$severity, "warning"), logical(1)))
    }, logical(1)))
    if (warning) "warning" else "success"
  }, character(1))
  for (status in c("execution_error", "invalid_data", "changed")) {
    if (status %in% statuses) {
      return(status)
    }
  }
  if (all(statuses == "not_validated")) {
    return("not_validated")
  }
  if ("not_validated" %in% statuses) {
    return("partial")
  }
  if ("warning" %in% statuses) "warning" else "success"
}
