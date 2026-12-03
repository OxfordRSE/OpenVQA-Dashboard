#' Render a scoped file tree and staged input-file transfers.
#' @param id Shiny module ID.
#' @param scope Function resolving current catalogue selections and collection root.
#' @param busy Reactive function indicating an active validation process.
#' @param refresh_validation Callback refreshing evidence status after edits or directory refresh.
#' @return Module server result for an assessment-scoped read-only browser.
#' @noRd
data_server <- function(id, scope, busy, refresh_validation) {
  shiny::moduleServer(id, function(input, output, session) {
    ns <- session$ns
    selection <- shiny::reactive(tryCatch(scope(), error = function(error) {
      list(project = NULL, assessment = NULL, key = NULL, error = conditionMessage(error))
    }))
    refresh <- shiny::reactiveVal(0L)
    shiny::observeEvent(selection(),
      {
        refresh(shiny::isolate(refresh()) + 1L)
      },
      ignoreNULL = FALSE
    )
    target <- function(state) {
      assessment <- state$assessment
      if (is.null(assessment)) {
        id <- input$assessment
        if (is.null(id) || !id %in% names(state$project$assessments)) {
          stop("Choose an assessment to browse its inputs.", call. = FALSE)
        }
        assessment <- state$project$assessments[[id]]
      }
      path <- readable_directory(assessment$path)
      if (!identical(path, assessment$path) ||
        !path_in_collection(path, readable_directory(state$project$path))) {
        stop("Assessment directory changed. Reload the project.", call. = FALSE)
      }
      path
    }
    inventory <- shiny::reactive({
      state <- selection()
      shiny::req(state$project)
      if (is.null(state$assessment)) shiny::req(input$assessment)
      assessment <- target(state)
      root <- readable_directory(file.path(assessment, "inputs"))
      if (!path_in_collection(root, assessment)) {
        stop("Inputs directory is outside this assessment.", call. = FALSE)
      }
      data_inventory(root, paste0(
        state$key, "_", if (is.null(state$assessment)) input$assessment else "selected",
        "_", refresh()
      ))
    })
    shiny::observeEvent(input$refresh, {
      refresh(shiny::isolate(refresh()) + 1L)
      refresh_validation()
    })
    output$browser <- shiny::renderUI({
      state <- selection()
      if (!is.null(state$error)) {
        return(shiny::p(state$error, role = "alert"))
      }
      shiny::req(state$project)
      bslib::layout_columns(
        shiny::tags$div(
          if (is.null(state$assessment)) {
            shiny::tagList(
              shiny::selectInput(ns("assessment"), "Assessment",
                choices = c("Choose an assessment" = "", stats::setNames(
                  names(state$project$assessments),
                  vapply(state$project$assessments, function(item) item$name, character(1))
                ))
              ),
              shiny::tags$hr()
            )
          },
          shiny::tags$h3("Download", class = "h6"),
          shiny::uiOutput(ns("download_control"))
        ),
        shiny::tags$div(shiny::uiOutput(ns("files")), shiny::uiOutput(ns("preview"))),
        col_widths = c(4, 8)
      )
    })
    output$files <- shiny::renderUI({
      state <- selection()
      if (is.null(state$assessment) && !isTRUE(nzchar(input$assessment))) {
        return(shiny::p("Choose an assessment to view its inputs.", class = "text-body"))
      }
      tryCatch(
        {
          tree <- inventory()
          shiny::tagList(
            shiny::tags$div(
              class = "d-flex align-items-center justify-content-between gap-3 mb-2",
              shiny::tags$h2("inputs/", class = "h5 mb-0"),
              shiny::actionButton(ns("refresh"), "Refresh file list", class = "btn-primary")
            ),
            shiny::tags$p(tree$root, class = "small text-break"),
            if (!length(tree$nodes)) shiny::p("This inputs directory is empty."),
            # Keep file buttons mounted while preview selection changes, preserving keyboard focus.
            data_tree_ui(tree$nodes, ns, shiny::isolate(input$file)),
            if (tree$truncated) shiny::p("Showing the first 1,000 entries.", class = "small")
          )
        },
        error = function(error) shiny::p(conditionMessage(error), role = "alert")
      )
    })
    output$preview <- shiny::renderUI({
      shiny::req(input$file)
      tryCatch(
        {
          tree <- inventory()
          if (!input$file %in% names(tree$files)) {
            return(NULL)
          }
          path <- resolve_data_file(tree, input$file)
          preview <- input_preview(path)
          shiny::tagList(
            shiny::tags$h3(basename(path), class = "h6 mt-4"),
            shiny::tags$p(paste("Rows:", preview$rows, "· Columns:", preview$columns),
              class = "small"
            ),
            shiny::tags$div(class = "table-responsive", shiny::tags$table(
              class = "table table-sm table-striped",
              shiny::tags$thead(shiny::tags$tr(lapply(names(preview$data), function(name) {
                shiny::tags$th(name, scope = "col")
              }))),
              shiny::tags$tbody(lapply(seq_len(nrow(preview$data)), function(row) {
                shiny::tags$tr(lapply(preview$data, function(column) {
                  shiny::tags$td(class = "text-break", as.character(column[[row]]))
                }))
              }))
            )),
            shiny::tags$p("First 10 rows · read-only preview", class = "small text-body")
          )
        },
        error = function(error) shiny::p(conditionMessage(error), role = "alert")
      )
    })
    output$download_control <- shiny::renderUI({
      tree <- inventory()
      files <- tree$files
      choices <- stats::setNames(names(files), vapply(
        files, function(item) item$relative,
        character(1)
      ))
      shiny::tagList(
        shiny::selectInput(ns("download_files"), "Files to download",
          choices = choices,
          selected = character(), multiple = TRUE
        ),
        shiny::uiOutput(ns("download_button"))
      )
    })
    output$download_button <- shiny::renderUI({
      ids <- input$download_files
      if (!length(ids)) {
        return(NULL)
      }
      shiny::req(all(ids %in% names(inventory()$files)))
      shiny::downloadButton(ns("download"),
        if (length(ids) == 1L) "Download file" else "Download selected files (.tar.gz)",
        class = "btn-primary"
      )
    })
    output$download <- shiny::downloadHandler(
      filename = function() {
        ids <- input$download_files
        shiny::req(length(ids) > 0L)
        if (length(ids) == 1L) basename(resolve_data_file(inventory(), ids)) else "inputs.tar.gz"
      },
      contentType = "application/octet-stream",
      content = function(file) prepare_input_download(inventory(), input$download_files, file)
    )
  })
}
