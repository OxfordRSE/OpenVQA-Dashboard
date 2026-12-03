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
