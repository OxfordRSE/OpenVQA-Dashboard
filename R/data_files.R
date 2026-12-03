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
