app_server <- function(input, output, session) {
  # Keep each session's catalogue stable so its IDs cannot shift during selection.
  backend <- shiny::reactive(local_backend_status(golem::get_golem_options("openvqa_dir")))
  catalogue <- shiny::reactive(discover_projects(golem::get_golem_options("projects_dir")))
  output$backend_status <- shiny::renderUI({
    status <- backend()
    connected <- status$status == "ok"
    # Pair the decorative dot with text so colour is not the only indication of status.
    shiny::tags$div(
      role = "status",
      shiny::tags$span(
        title = status$message,
        if (connected) {
          paste0("OpenVQA: v", status$version, " - connected")
        } else {
          "OpenVQA: unavailable - disconnected"
        },
        " ",
        shiny::tags$span(
          class = if (connected) "text-success" else "text-danger",
          `aria-hidden` = "true", "\u25cf"
        )
      ),
      if (!connected) shiny::p(status$message, class = "small mt-1 mb-0")
    )
  })
  output$projects_status <- shiny::renderText(catalogue()$message)
  output$projects_source <- shiny::renderText({
    path <- golem::get_golem_options("projects_dir")
    if (is.null(path)) "Not configured" else path
  })
  # Keep the grid independent of selection so clicking does not replace the focused button.
  output$project_cards <- shiny::renderUI(project_cards(catalogue()$projects))

  selected_project_id <- shiny::reactiveVal(NULL)
  selected_assessment_id <- shiny::reactiveVal(NULL)
  # Register only catalogue-owned button IDs; observers are cleaned up with the session.
  shiny::observe({
    lapply(names(catalogue()$projects), function(id) {
      shiny::observeEvent(input[[id]], {
        selected_assessment_id(NULL)
        selected_project_id(id)
      })
      # Scope the input to its project so delayed events cannot select another project's assessment.
      shiny::observeEvent(input[[paste0(id, "_assessment")]],
        {
          if (identical(selected_project_id(), id)) {
            value <- input[[paste0(id, "_assessment")]]
            selected_assessment_id(if (identical(value, "overview")) NULL else value)
          }
        },
        ignoreNULL = FALSE
      )
    })
  })

  selected_project <- shiny::reactive({
    id <- selected_project_id()
    # Depend on the click counter to recheck disk changes even when the same card is clicked again.
    if (!is.null(id)) {
      input[[id]]
    }
    resolve_catalogue_selection(catalogue(), id)
  })
  selected_assessment <- shiny::reactive({
    if (is.null(selected_assessment_id())) {
      return(NULL)
    }
    resolve_catalogue_selection(catalogue(), selected_project_id(), selected_assessment_id())
  })
  shiny::observeEvent(input$back_to_projects, {
    selected_assessment_id(NULL)
    selected_project_id(NULL)
  })
  shiny::observeEvent(input$project_overview, {
    shiny::req(selected_project_id())
    selected_assessment_id(NULL)
    # Keep the highlighted navigation in sync with programmatic returns.
    bslib::nav_select(paste0(selected_project_id(), "_assessment"), selected = "overview")
  })
  shiny::observe({
    bslib::nav_select("project_view",
      selected = if (is.null(selected_project_id())) "projects" else "assessments"
    )
  })
  output$project_navigation <- shiny::renderUI({
    if (is.null(selected_project_id())) {
      return(NULL)
    }
    shiny::tagList(
      shiny::actionButton("back_to_projects", "Back to projects", class = "btn-primary mb-3"),
      tryCatch(
        {
          project <- selected_project()
          navigation <- do.call(bslib::navset_pill_list, c(
            list(bslib::nav_panel("Project overview", value = "overview"), "Assessments"),
            lapply(names(project$assessments), function(id) {
              bslib::nav_panel(project$assessments[[id]]$name, value = id)
            }),
            list(
              id = paste0(selected_project_id(), "_assessment"),
              selected = "overview", well = FALSE, widths = c(12, 12)
            )
          ))
          shiny::tagList(
            shiny::tags$h2(project$name, class = "h5 text-break"),
            shiny::tags$div(
              class = "project-scope-navigation",
              htmltools::tagQuery(navigation)$find("a")$
                addClass(paste(
                "btn btn-outline-primary border border-primary rounded",
                "text-start fw-normal mb-1"
              ))$allTags()
            )
          )
        },
        error = function(error) shiny::p(conditionMessage(error))
      )
    )
  })
  output$assessment_title <- shiny::renderText({
    tryCatch(
      {
        project <- selected_project()
        if (is.null(project)) {
          return("Projects")
        }
        assessment <- selected_assessment()
        if (is.null(assessment)) project$name else paste(project$name, assessment$name, sep = " - ")
      },
      error = function(error) "Assessment unavailable"
    )
  })
  output$assessment_status <- shiny::renderText({
    tryCatch(
      {
        if (is.null(selected_project())) {
          return("Select a project.")
        }
        assessment <- selected_assessment()
        if (is.null(assessment)) {
          ""
        } else {
          ""
        }
      },
      error = function(error) paste(conditionMessage(error), "Return to projects and reload.")
    )
  })
  output$selection_status <- shiny::renderText({
    if (catalogue()$status != "ok") {
      return(NULL)
    }
    tryCatch(
      {
        project <- selected_project()
        if (is.null(project)) "Select a project." else paste("Selected project:", project$name)
      },
      error = function(error) conditionMessage(error)
    )
  })

  validation_run <- shiny::reactiveVal(NULL)
  validation_tick <- shiny::reactiveVal(0L)
  validation_state <- shiny::reactiveVal(NULL)
  validation_refresh <- shiny::reactiveVal(0L)

  stored_reports <- shiny::reactive({
    validation_refresh()
    lapply(names(catalogue()$projects), function(id) {
      tryCatch(
        {
          project <- resolve_catalogue_selection(catalogue(), id)
          list(
            report = read_validation_report(
              validation_report_path(project$path), project$path,
              golem::get_golem_options("openvqa_dir")
            ),
            error = NULL
          )
        },
        error = function(error) list(report = NULL, error = conditionMessage(error))
      )
    }) |> stats::setNames(names(catalogue()$projects))
  })
  current_report <- shiny::reactive({
    shiny::req(selected_project())
    stored_reports()[[selected_project_id()]]
  })
  expected_assessments <- shiny::reactive({
    project <- selected_project()
    shiny::req(project)
    assessment <- selected_assessment()
    if (is.null(assessment)) {
      vapply(project$assessments, function(item) item$name, character(1))
    } else {
      assessment$name
    }
  })
  active_validation <- shiny::reactive({
    validation_state()
    run <- validation_run()
    if (!is.null(run) && run$status == "running") run else NULL
  })
  scope_validation_status <- shiny::reactive({
    run <- active_validation()
    project <- selected_project()
    if (!is.null(run) && !is.null(project) && identical(run$source, project$path) &&
      (is.null(run$assessment) || run$assessment %in% expected_assessments())) {
      return("running")
    }
    entry <- current_report()
    if (!is.null(entry$error)) {
      "execution_error"
    } else {
      validation_status(entry$report, expected_assessments(), selected_project()$path)
    }
  })
  shiny::observe({
    lapply(names(catalogue()$projects), function(id) {
      output[[paste0(id, "_validation")]] <- shiny::renderUI({
        entry <- stored_reports()[[id]]
        project <- catalogue()$projects[[id]]
        run <- active_validation()
        status <- if (!is.null(run) && identical(run$source, project$path)) {
          "running"
        } else if (!is.null(entry$error)) {
          "execution_error"
        } else {
          validation_status(
            entry$report,
            vapply(project$assessments, function(item) item$name, character(1)), project$path
          )
        }
        validation_indicator(status, show_label = FALSE)
      })
    })
  })
  output$project_collection_notice <- shiny::renderUI({
    if (catalogue()$status != "ok") shiny::p(catalogue()$message, role = "status")
  })
  shiny::observeEvent(selected_project_id(),
    {
      validation_refresh(shiny::isolate(validation_refresh()) + 1L)
    },
    ignoreNULL = FALSE
  )

  shiny::observeEvent(input$validate_run, {
    current <- validation_run()
    if (!is.null(current) && current$status == "running") {
      return()
    }
    tryCatch(
      {
        project <- resolve_catalogue_selection(catalogue(), selected_project_id())
        shiny::req(project)
        assessment <- resolve_catalogue_selection(
          catalogue(), selected_project_id(), selected_assessment_id()
        )
        name <- if (is.null(selected_assessment_id())) NULL else assessment$name
        cleanup_validation_run(current)
        run <- start_validation_run(golem::get_golem_options("openvqa_dir"), project, name)
        validation_run(run)
        validation_state(list(status = run$status, message = run$message))
      },
      error = function(error) {
        shiny::showNotification(conditionMessage(error), type = "error", duration = NULL)
      }
    )
  })
  shiny::observe({
    run <- validation_run()
    if (is.null(run) || run$status != "running") {
      return()
    }
    shiny::invalidateLater(250, session)
    poll_validation_run(run)
    validation_state(list(status = run$status, message = run$message))
    validation_tick(shiny::isolate(validation_tick()) + 1L)
    if (run$status != "running") {
      validation_refresh(shiny::isolate(validation_refresh()) + 1L)
      if (run$status == "execution_error") {
        shiny::showNotification(run$message, type = "error", duration = NULL)
      }
    }
  })
  shiny::observeEvent(input$cancel_validation, {
    run <- validation_run()
    if (!is.null(run) && run$status == "running") {
      cleanup_validation_run(run)
      validation_state(list(status = run$status, message = run$message))
      validation_tick(shiny::isolate(validation_tick()) + 1L)
      validation_refresh(shiny::isolate(validation_refresh()) + 1L)
      shiny::showNotification("Validation cancelled. Previous report restored.", duration = 5)
    }
  })
  session$onSessionEnded(function() cleanup_validation_run(shiny::isolate(validation_run())))

  output$project_settings_control <- shiny::renderUI({
    if (is.null(selected_project_id())) {
      return(NULL)
    }
    shiny::actionButton("project_settings", "Project settings", class = "btn-primary")
  })
  shiny::observeEvent(input$project_settings, {
    shiny::req(selected_project_id())
    shiny::showModal(shiny::modalDialog(
      title = "Project settings",
      "Project settings from params.yaml will be available here in a future update.",
      easyClose = TRUE, footer = shiny::modalButton("Close")
    ))
  })

  output$validation_controls <- shiny::renderUI({
    run <- active_validation()
    if (!is.null(run)) {
      return(shiny::actionButton("cancel_validation",
        shiny::tagList(
          shiny::tags$span(class = "spinner-border spinner-border-sm me-2", "aria-hidden" = "true"),
          "Cancel validation"
        ),
        class = "btn-outline-danger",
        title = paste(run$project, if (is.null(run$assessment)) "whole project" else run$assessment)
      ))
    }
    tryCatch(
      {
        shiny::req(selected_project())
        assessment <- selected_assessment()
        shiny::actionButton("validate_run",
          if (is.null(assessment)) "Validate project" else "Validate assessment",
          class = "btn-primary", disabled = backend()$status != "ok"
        )
      },
      error = function(error) NULL
    )
  })
  output$validation_overview <- shiny::renderUI({
    project <- selected_project()
    shiny::req(project)
    entry <- current_report()
    report <- entry$report
    assessment <- selected_assessment()
    shiny::tagList(
      shiny::tags$div(
        class = "d-flex align-items-center justify-content-between mb-3",
        shiny::tags$h2("Validation", class = "h5 mb-0"),
        validation_indicator(scope_validation_status())
      ),
      if (!is.null(entry$error)) shiny::p(entry$error, class = "text-danger"),
      validation_report_ui(report, if (is.null(assessment)) NULL else assessment$name,
        expected = expected_assessments(), project_path = project$path
      )
    )
  })
  output$validation_summary <- shiny::renderUI({
    validation_indicator(scope_validation_status())
  })
  output$validation_download <- shiny::renderUI({
    shiny::req(current_report()$report)
    shiny::downloadButton("validation_report", "Download JSON", class = "btn-outline-primary")
  })
  output$validation_results <- shiny::renderUI({
    entry <- current_report()
    if (!is.null(entry$error)) {
      return(shiny::p(entry$error, class = "text-danger"))
    }
    if (is.null(entry$report)) {
      return(shiny::p("No saved validation report."))
    }
    assessment <- selected_assessment()
    validation_report_ui(entry$report, if (is.null(assessment)) NULL else assessment$name,
      expected = expected_assessments(), project_path = selected_project()$path
    )
  })
  visible_validation <- shiny::reactive({
    run <- validation_run()
    project <- tryCatch(selected_project(), error = function(error) NULL)
    if (is.null(run) || is.null(project) || !identical(project$path, run$source)) {
      return(NULL)
    }
    run
  })
  output$validation_activity <- shiny::renderUI({
    validation_state()
    run <- visible_validation()
    if (is.null(run)) {
      return(shiny::p("No activity in this session."))
    }
    shiny::tagList(
      shiny::tags$div(
        class = "d-flex align-items-center gap-3 mb-3",
        shiny::tags$strong(if (is.null(run$assessment)) "Project validation" else run$assessment),
        shiny::tags$span(role = "status", run$message)
      ),
      if (!is.null(run$exit_status)) {
        shiny::p(paste("Exit status:", run$exit_status), class = "small")
      },
      shiny::tags$details(
        shiny::tags$summary("Console output"),
        shiny::tags$h3("stdout", class = "h6 mt-3"), shiny::verbatimTextOutput("validation_stdout"),
        shiny::tags$h3("stderr", class = "h6"), shiny::verbatimTextOutput("validation_stderr")
      )
    )
  })
  output$validation_stdout <- shiny::renderText({
    validation_tick()
    visible_validation()$stdout
  })
  output$validation_stderr <- shiny::renderText({
    validation_tick()
    visible_validation()$stderr
  })
  output$validation_report <- shiny::downloadHandler(
    filename = function() "validation-report.json",
    contentType = "application/json",
    content = function(file) {
      project <- selected_project()
      shiny::req(project, current_report()$report)
      path <- validation_report_path(project$path)
      shiny::req(read_validation_report(
        path, project$path, golem::get_golem_options("openvqa_dir")
      ))
      writeBin(validation_report_bytes(path), file)
    }
  )
  data_server("data",
    scope = function() {
      project <- resolve_catalogue_selection(catalogue(), selected_project_id())
      assessment <- if (is.null(selected_assessment_id())) {
        NULL
      } else {
        resolve_catalogue_selection(catalogue(), selected_project_id(), selected_assessment_id())
      }
      list(
        project = project, assessment = assessment,
        key = paste(selected_project_id(), selected_assessment_id(), sep = "_")
      )
    },
    busy = shiny::reactive(!is.null(active_validation())),
    refresh_validation = function() {
      validation_refresh(shiny::isolate(validation_refresh()) + 1L)
    }
  )
  invisible(list(project = selected_project, assessment = selected_assessment))
}
