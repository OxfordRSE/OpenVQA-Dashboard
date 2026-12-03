#' Inventory one project/assessment without traversing links or unbounded directory trees.
#' @param root Canonical catalogue-selected directory.
#' @param prefix Server-owned scope/generation prefix for opaque file IDs.
#' @param limit Maximum displayed entries.
#' @return Nested nodes, downloadable file paths and a truncation flag.
#' @noRd
data_inventory <- function(root, prefix, limit = 1000L) {
  root <- readable_directory(root)
  scan <- new.env(parent = emptyenv())
  scan$files <- list()
  scan$count <- 0L
  scan$truncated <- FALSE
  walk <- function(path) {
    readable_directory(path)
    entries <- sort(list.files(path, full.names = TRUE, all.files = TRUE, no.. = TRUE),
      method = "radix"
    )
    nodes <- list()
    for (entry in entries) {
      if (scan$count >= limit) {
        scan$truncated <- TRUE
        break
      }
      scan$count <- scan$count + 1L
      relative <- substring(entry, nchar(root) + 2L)
      linked <- fs::is_link(entry)
      node <- list(
        name = basename(entry), relative = relative, linked = linked,
        directory = !linked && dir.exists(entry)
      )
      if (node$directory) {
        node$children <- walk(entry)
      } else if (!linked && file_test("-f", entry)) {
        id <- paste0(prefix, "_file_", scan$count)
        scan$files[[id]] <- list(path = entry, relative = relative)
        node$id <- id
        node$size <- file.info(entry)$size
      }
      nodes[[length(nodes) + 1L]] <- node
    }
    nodes
  }
  nodes <- walk(root)
  list(root = root, nodes = nodes, files = scan$files, truncated = scan$truncated)
}

#' Resolve a displayed file again before sending bytes to the browser.
#' @param inventory Server-owned inventory.
#' @param id Opaque file ID from a browser selection.
#' @return Canonical regular-file path within the selected directory; stops on changes/escapes.
#' @noRd
resolve_data_file <- function(inventory, id) {
  if (!is.character(id) || length(id) != 1L || !id %in% names(inventory$files)) {
    stop("Select a file from the current directory.", call. = FALSE)
  }
  path <- inventory$files[[id]]$path
  canonical <- normalizePath(path, winslash = "/", mustWork = TRUE)
  if (!file_test("-f", canonical) || !identical(canonical, path) ||
    !path_in_collection(canonical, readable_directory(inventory$root))) {
    stop("File changed or is outside the selected directory. Refresh the tree.", call. = FALSE)
  }
  canonical
}

#' Read a small CSV preview and count records without loading all rows into memory.
#' @param path Resolved input file path.
#' @return First ten rows, column headers and record count for CSV files up to 10 MB.
#' @noRd
input_preview <- function(path) {
  if (tolower(tools::file_ext(path)) != "csv") {
    stop("Preview is available for CSV files. You can download this file instead.", call. = FALSE)
  }
  # Bound parsing work, including exceptionally long fields in malformed files.
  if (file.info(path)$size > 10 * 1024^2) {
    stop("Preview is limited to CSV files up to 10 MB. Download this file to inspect it.",
      call. = FALSE
    )
  }
  withCallingHandlers(
    {
      data <- utils::read.csv(path,
        nrows = 10L, check.names = FALSE, row.names = NULL,
        stringsAsFactors = FALSE
      )
      fields <- utils::count.fields(path,
        sep = ",", quote = "\"", comment.char = "",
        blank.lines.skip = TRUE
      )
      records <- fields[!is.na(fields)]
      if (!length(records) || any(records != ncol(data))) {
        stop("CSV rows have inconsistent column counts.", call. = FALSE)
      }
      list(data = data, rows = length(records) - 1L, columns = ncol(data))
    },
    warning = function(warning) {
      if (grepl("incomplete final line", conditionMessage(warning), fixed = TRUE)) {
        invokeRestart("muffleWarning")
      } else {
        stop(conditionMessage(warning), call. = FALSE)
      }
    }
  )
}

#' Download original bytes, bundling multiple selected files in a portable archive.
#' @param inventory Server-owned inputs inventory.
#' @param ids Selected opaque file IDs.
#' @param destination Download output path.
#' @return Destination path; stops if any selection is invalid or cannot be copied.
#' @noRd
prepare_input_download <- function(inventory, ids, destination) {
  if (!length(ids) || anyDuplicated(ids)) stop("Select input files to download.", call. = FALSE)
  paths <- vapply(ids, function(id) resolve_data_file(inventory, id), character(1))
  if (length(paths) == 1L) {
    if (!file.copy(paths, destination)) stop("Could not prepare this file for download.")
  } else {
    staging <- tempfile("openvqa-download-")
    dir.create(staging)
    on.exit(unlink(staging, recursive = TRUE), add = TRUE)
    relative <- vapply(ids, function(id) inventory$files[[id]]$relative, character(1))
    for (index in seq_along(paths)) {
      target <- file.path(staging, relative[[index]])
      dir.create(dirname(target), recursive = TRUE, showWarnings = FALSE)
      if (!file.copy(paths[[index]], target)) stop("Could not prepare input files for download.")
    }
    # Internal tar needs relative paths; restore the process directory before returning to Shiny.
    destination <- normalizePath(destination, winslash = "/", mustWork = FALSE)
    previous <- setwd(staging)
    on.exit(setwd(previous), add = TRUE, after = FALSE)
    utils::tar(destination, files = relative, compression = "gzip", tar = "internal")
  }
  destination
}

#' Check and stage a single CSV without touching existing input data.
#' @param upload Shiny fileInput record.
#' @param assessment Canonical selected assessment directory.
#' @return Pending upload metadata; caller removes its staged file on discard/session end.
#' @noRd
stage_input_upload <- function(upload, assessment) {
  name <- upload$name
  if (!is.character(name) || length(name) != 1L || is.na(name) ||
    !grepl("^[A-Za-z0-9][A-Za-z0-9_.-]*[.]csv$", name)) {
    stop("Use a CSV filename with letters, numbers, dots, underscores or hyphens.", call. = FALSE)
  }
  inputs <- readable_directory(file.path(assessment, "inputs"))
  if (!path_in_collection(inputs, readable_directory(assessment))) {
    stop("Inputs directory is outside this assessment.", call. = FALSE)
  }
  destination <- file.path(inputs, name)
  before <- input_file_hash(destination)
  # Parsing checks format only; scientific checks remain in OpenVQA after Apply.
  parsed <- withCallingHandlers(
    utils::read.csv(
      text = paste(readLines(upload$datapath, warn = FALSE), collapse = "\n"),
      check.names = FALSE, stringsAsFactors = FALSE
    ),
    warning = function(warning) stop(conditionMessage(warning), call. = FALSE)
  )
  fields <- utils::count.fields(upload$datapath,
    sep = ",", quote = "\"",
    comment.char = "", blank.lines.skip = TRUE
  )
  fields <- fields[!is.na(fields)]
  if (!ncol(parsed) || !length(fields) || any(fields != ncol(parsed)) ||
    any(!nzchar(trimws(names(parsed)))) || anyDuplicated(names(parsed))) {
    stop("CSV must have unique non-empty column names and consistent row lengths.", call. = FALSE)
  }
  staged <- tempfile("openvqa-upload-", fileext = ".csv")
  if (!file.copy(upload$datapath, staged)) stop("Could not stage the upload.", call. = FALSE)
  list(
    name = name, staged = staged, destination = destination, inputs = inputs,
    assessment = assessment, before = before, rows = nrow(parsed), columns = ncol(parsed)
  )
}

#' Identify a regular input file without following a replacement symlink.
#' @param path Input-file path.
#' @return MD5 string, or NULL for an absent file. Stops on links, non-files or failed hashing.
#' @noRd
input_file_hash <- function(path) {
  if (fs::is_link(path) || dir.exists(path) ||
    (file.exists(path) && !file_test("-f", path))) {
    stop("Input path is not a regular file.")
  }
  if (!file.exists(path)) {
    return(NULL)
  }
  hash <- unname(tools::md5sum(path))
  if (is.na(hash)) stop("Cannot read input file.", call. = FALSE)
  hash
}

#' Publish a reviewed CSV while preserving the previous file on failure or concurrent edits.
#' @param pending Metadata from stage_input_upload().
#' @return Destination path. The caller must resolve the catalogue selection again before applying.
#' @noRd
apply_input_upload <- function(pending) {
  if (!identical(readable_directory(pending$inputs), pending$inputs) ||
    !identical(input_file_hash(pending$destination), pending$before)) {
    stop("Inputs changed since this upload was staged. Stage it again.", call. = FALSE)
  }
  temporary <- tempfile(".upload-", tmpdir = pending$inputs, fileext = ".tmp")
  on.exit(unlink(temporary), add = TRUE)
  if (!file.copy(pending$staged, temporary)) stop("Could not prepare uploaded CSV.")
  # Serialise dashboard replacements of this file, then recheck the reviewed original.
  lock <- paste0(pending$destination, ".upload.lock")
  if (!isTRUE(suppressWarnings(file.link(temporary, lock)))) stop("Input file is being updated.")
  on.exit(unlink(lock), add = TRUE)
  if (!identical(input_file_hash(pending$destination), pending$before)) {
    stop("Input file changed before replacement.", call. = FALSE)
  }
  saved <- if (is.null(pending$before)) {
    file.link(temporary, pending$destination)
  } else {
    file.rename(temporary, pending$destination)
  }
  if (!isTRUE(saved)) stop("Could not apply upload; the previous input was retained.")
  pending$destination
}

#' Stage a selection of CSVs, removing all staged copies if any file is rejected.
#' @param uploads Shiny fileInput data frame (one row per selected file).
#' @param assessment Canonical selected assessment directory.
#' @return List of metadata records from stage_input_upload().
#' @noRd
stage_input_uploads <- function(uploads, assessment) {
  if (!is.data.frame(uploads) || !nrow(uploads) ||
    anyDuplicated(tolower(uploads$name))) {
    stop("Choose CSV files with distinct filenames.", call. = FALSE)
  }
  staged <- list()
  complete <- FALSE
  on.exit(if (!complete) unlink(vapply(staged, function(item) item$staged, character(1))))
  for (row in seq_len(nrow(uploads))) {
    staged[[row]] <- stage_input_upload(uploads[row, , drop = FALSE], assessment)
  }
  complete <- TRUE
  staged
}

#' Compare saved input-byte evidence to current CSV files, including additions/removals.
#' @param child Saved assessment report.
#' @param assessment Current assessment directory.
#' @return TRUE for detected changes, FALSE for matching bytes, NA when evidence is unavailable.
#' @noRd
validation_inputs_changed <- function(child, assessment) {
  manifest <- child$validation$inputs
  if (is.null(child) || !identical(manifest$algorithm, "csv-md5-v1") ||
    !isTRUE(manifest$stable)) {
    return(NA)
  }
  tryCatch(
    {
      inputs <- readable_directory(file.path(assessment, "inputs"))
      if (!path_in_collection(inputs, readable_directory(assessment))) {
        return(NA)
      }
      files <- sort(list.files(inputs, pattern = "[.]csv$", full.names = TRUE),
        method = "radix"
      )
      current <- vapply(files, input_file_hash, character(1))
      names(current) <- if (length(files)) paste0("inputs/", basename(files)) else character()
      stored <- vapply(manifest$files, function(file) file$hash, character(1))
      names(stored) <- vapply(manifest$files, function(file) file$path, character(1))
      !identical(
        current[order(names(current), method = "radix")],
        stored[order(names(stored), method = "radix")]
      )
    },
    error = function(error) NA
  )
}
