app_ui <- function(request, theme_file = NULL) {
  # The development launcher sources files directly, without installing the package.
  description <- system.file("DESCRIPTION", package = "openvqadashboard")
  if (!nzchar(description)) {
    description <- "DESCRIPTION"
  }
  dashboard_version <- read.dcf(description, fields = "Version")[[1]]
  # Explicit selection prevents an unrelated ancestor brand from affecting the app.
  brand <- if (is.null(theme_file)) FALSE else theme_file
  theme <- bslib::bs_theme(brand = brand)
  colours <- bslib::bs_get_variables(theme, c("primary", "primary-bg-subtle"))
  # Resolve brand colours before setting component defaults; bslib handles contrast.
  theme <- bslib::bs_theme_update(
    theme,
    "navbar-bg" = unname(colours["primary"]),
    "bslib-sidebar-bg" = unname(colours["primary-bg-subtle"])
  )
  # Bootstrap cannot coordinate a child strip with its parent's hover/focus state.
  theme <- bslib::bs_add_rules(theme, "
    .project-card-control:hover .project-card-meta,
    .project-card-control:focus .project-card-meta {
      @extend .text-bg-primary;
    }
    // Navigation link colours otherwise override the outline button's theme colours.
    .project-scope-navigation .nav-link:not(.active) {
      @extend .text-primary;
    }
    .project-scope-navigation .nav-link:not(.active):hover,
    .project-scope-navigation .nav-link:not(.active):focus-visible {
      @extend .text-bg-primary;
    }
  ")

  bslib::page_sidebar(
    title = "OpenVQA-Dashboard",
    theme = theme,
    sidebar = bslib::sidebar(
      width = 260,
      fillable = TRUE,
      open = list(desktop = "open", mobile = "closed"),
      shiny::uiOutput("project_navigation"),
      shiny::tags$div(
        class = "small text-break",
        shiny::tags$h2("Project source", class = "h6"),
        shiny::p("Local filesystem", class = "mb-0"),
        shiny::textOutput("projects_source")
      ),
      shiny::tags$div(
        class = "mt-auto pt-4 small",
        shiny::tags$h2("Versions", class = "h6 text-body"),
        shiny::p(paste0("R: v", getRversion()), class = "mb-1"),
        shiny::p(paste0("Dashboard: v", dashboard_version), class = "mb-1"),
        shiny::uiOutput("backend_status")
      )
    ),
    # Cap cards even when bslib switches to full-width grid columns on mobile.
    shiny::tags$head(shiny::tags$style(shiny::HTML("
      .project-card { aspect-ratio: 1 / 1; max-width: 220px; min-width: 0; min-height: 0; }
      .project-card-control {
        border-radius: inherit;
      }
    "))),
    shiny::tags$div(
      class = "d-flex align-items-center justify-content-between flex-wrap gap-3",
      shiny::tags$h1(shiny::textOutput("assessment_title", inline = TRUE), class = "h3 mb-0"),
      shiny::uiOutput("project_settings_control")
    ),
    # Hidden navigation needs fill roles on its containers to retain the full-height workspace.
    bslib::navset_hidden(
      id = "project_view",
      bslib::nav_panel(
        "Projects",
        value = "projects",
        shiny::uiOutput("project_collection_notice"),
        shiny::uiOutput("project_cards")
      ),
      bslib::nav_panel(
        "Assessments",
        value = "assessments",
        bslib::navset_card_tab(
          id = "workspace_view", selected = "Overview",
          bslib::nav_panel("Overview", shiny::uiOutput("validation_overview")),
          bslib::nav_panel("Inputs", shiny::uiOutput(shiny::NS("data")("browser"))),
          bslib::nav_panel(
            "Validation",
            shiny::tags$div(
              class = "d-flex justify-content-between align-items-center flex-wrap gap-3 mb-3",
              shiny::uiOutput("validation_summary"),
              shiny::tags$div(
                class = "d-flex align-items-center flex-wrap gap-2",
                shiny::uiOutput("validation_download"), shiny::uiOutput("validation_controls")
              )
            ),
            shiny::uiOutput("validation_results")
          ),
          bslib::nav_panel(
            "Analysis",
            shiny::p("Run and monitor OpenVQA analyses here in a future update.")
          ),
          bslib::nav_panel(
            "Results",
            shiny::p("Browse and download output CSV and Excel files here in a future update.")
          ),
          bslib::nav_panel(
            "Figures",
            shiny::p("Create interactive Plotly figures and download them here in a future update.")
          ),
          bslib::nav_panel("Activity", shiny::uiOutput("validation_activity")),
          footer = shiny::tags$div(role = "status", shiny::textOutput("assessment_status"))
        )
      )
    ) |>
      bslib::as_fill_carrier() |>
      bslib::as_fill_carrier(css_selector = ".tab-content") |>
      bslib::as_fill_carrier(css_selector = ".tab-pane")
  )
}

#' Render grouped backend evidence, keeping skipped checks and missing coverage visible.
#' @param report A checked version-0.1 run report.
#' @param assessment Optional assessment name; its report is displayed without an outer accordion.
#' @param expected Expected assessment names, including any without saved evidence.
#' @param project_path Optional source project path for input-byte change indicators.
#' @return Escaped Shiny tags; no scientific conclusions are derived from log text.
#' @noRd
validation_report_ui <- function(report, assessment = NULL, expected = NULL, project_path = NULL) {
  children <- validation_assessments(report)
  selected <- unique(c(
    expected,
    unlist(report$scope$assessments, use.names = FALSE), names(children)
  ))
  if (!is.null(assessment)) selected <- assessment
  panels <- lapply(selected, function(name) {
    child <- children[[name]]
    body <- if (is.null(child)) {
      shiny::p("Not validated yet. Run validation to see checks.", class = "mb-0")
    } else {
      shiny::tagList(
        shiny::p(validation_time(child$ended_at), class = "small mb-3"),
        validation_issues_ui(child),
        do.call(bslib::accordion, c(lapply(child$validation$stages, function(stage) {
          warnings <- sum(vapply(stage$checks, function(check) {
            identical(check$severity, "warning")
          }, logical(1)))
          title <- paste(if (stage$stage == "crossfile") "Cross-file" else "Schema",
            stage$status,
            sep = " · "
          )
          if (warnings) title <- paste(title, paste(warnings, "warnings"), sep = " · ")
          bslib::accordion_panel(title,
            if (!is.null(stage$reason)) shiny::p(stage$reason),
            validation_checks_ui(stage$checks),
            value = stage$stage
          )
        }), list(open = FALSE)))
      )
    }
    if (is.null(assessment)) {
      bslib::accordion_panel(
        shiny::tags$span(
          class = "d-flex align-items-center gap-3 flex-wrap",
          shiny::tags$span(name),
          validation_indicator(validation_status(report, name, project_path))
        ),
        body,
        value = name
      )
    } else {
      body
    }
  })
  shiny::tagList(
    if (!is.null(report$error)) {
      shiny::p(paste(report$error$stage, report$error$message, sep = ": "), class = "text-danger")
    },
    if (!is.null(report$settings$warning)) shiny::p(report$settings$warning),
    if (is.null(report) && is.null(assessment)) {
      shiny::p("No saved validation report. Run validation to check these inputs.")
    },
    if (is.null(assessment) && length(panels)) {
      do.call(bslib::accordion, c(panels, list(open = FALSE)))
    } else {
      panels
    }
  )
}

#' Surface diagnostics independently of the collapsed full check tables.
#' @param child One assessment report.
#' @return Diagnostic tags, empty when there are no issues.
#' @noRd
validation_issues_ui <- function(child) {
  issues <- unlist(lapply(child$validation$stages, function(stage) {
    Filter(function(check) {
      identical(check$status, "fail") ||
        identical(check$severity, "warning")
    }, stage$checks)
  }), recursive = FALSE)
  shiny::tagList(
    if (!is.null(child$error)) {
      shiny::tags$div(class = "alert alert-danger", role = "alert", child$error$message)
    },
    if (length(issues)) {
      shiny::tags$section(
        shiny::tags$h3("Warnings and errors", class = "h6"),
        shiny::tags$ul(class = "list-unstyled", lapply(issues, function(check) {
          error <- identical(check$status, "fail")
          shiny::tags$li(
            class = paste(
              "border-start border-3 ps-3 py-1 mb-2",
              if (error) "border-danger" else "border-warning"
            ),
            shiny::tags$strong(if (error) "Error: " else "Warning: "),
            if (!is.null(check$file) && !startsWith(check$message, check$file)) {
              shiny::tags$span(check$file, " — ")
            },
            check$message
          )
        }))
      )
    }
  )
}

#' Keep long check IDs out of the message column and highlight non-blocking warnings.
#' @param checks Backend check records for one stage.
#' @return Responsive check table, or NULL for an empty stage.
#' @noRd
validation_checks_ui <- function(checks) {
  if (!length(checks)) {
    return(NULL)
  }
  shiny::tags$div(class = "table-responsive", shiny::tags$table(
    class = "table table-sm align-top",
    # Fixed geometry prevents disclosure contents from changing neighbouring column widths.
    style = "table-layout: fixed; width: 100%; min-width: 48rem;",
    shiny::tags$colgroup(lapply(c(10, 40, 20, 30), function(width) {
      shiny::tags$col(style = paste0("width: ", width, "%;"))
    })),
    shiny::tags$thead(shiny::tags$tr(lapply(
      c("Result", "Message", "File", "Details"),
      function(label) shiny::tags$th(scope = "col", label)
    ))),
    shiny::tags$tbody(lapply(checks, function(check) {
      error <- identical(check$status, "fail")
      warning <- identical(check$severity, "warning")
      shiny::tags$tr(
        class = if (error) "table-danger" else if (warning) "table-warning" else "table-success",
        shiny::tags$td(
          class = "text-nowrap",
          if (error) "Error" else if (warning) "Warning" else "Passed"
        ),
        shiny::tags$td(class = "text-break", check$message),
        shiny::tags$td(class = "text-break", check$file),
        shiny::tags$td(shiny::tags$details(
          shiny::tags$summary("Details", class = "text-nowrap"),
          shiny::tags$code(class = "text-body text-break", check$check_id),
          if (!is.null(check$details)) shiny::p(check$details, class = "mb-0 text-break"),
          if (!is.null(check$extra_columns)) {
            shiny::p("Extra columns: ", check$extra_columns, class = "mb-0 text-break")
          }
        ))
      )
    }))
  ))
}

#' Render catalogue entries as accessible square cards in a responsive bslib grid.
#'
#' @param projects Server-owned project entries from discover_projects().
#' @return A grid of cards, or NULL for no projects. Action buttons use catalogue
#'   IDs as Shiny input IDs, keeping folder names and paths out of input handling.
#' @noRd
project_cards <- function(projects) {
  if (!length(projects)) {
    return(NULL)
  }
  cards <- lapply(names(projects), function(id) {
    project <- projects[[id]]
    count <- length(project$assessments)
    assessments <- paste(count, if (count == 1L) "assessment" else "assessments")
    bslib::card(
      class = "project-card list-group", fill = FALSE,
      bslib::card_body(
        padding = 0,
        # Put content inside the native button so Bootstrap's hover colours are inherited.
        shiny::actionButton(
          inputId = id,
          label = shiny::tags$span(
            class = "d-flex flex-column",
            shiny::tags$span(
              project$name,
              role = "heading", `aria-level` = "3",
              class = "h5 text-reset text-break p-3 pb-5 mb-0"
            ),
            shiny::tags$span(
              shiny::tags$span(assessments),
              shiny::tags$span(
                class = "d-inline-flex gap-2",
                shiny::uiOutput(paste0(id, "_validation"), inline = TRUE),
                validation_indicator("unavailable", show_label = FALSE, operation = "Analysis")
              ),
              class = paste(
                "project-card-meta bg-secondary-subtle text-secondary-emphasis",
                "position-absolute bottom-0 start-0 fw-normal w-100 px-3 py-1 small",
                "d-flex justify-content-between align-items-center"
              )
            )
          ),
          class = paste(
            "project-card-control position-absolute top-0 start-0 w-100 h-100 border-0",
            "list-group-item list-group-item-action d-flex flex-column p-0 text-start",
            "focus-ring focus-ring-primary"
          ),
          `aria-label` = paste("Select project", project$name, "with", assessments),
          `aria-describedby` = paste0(id, "_validation")
        )
      )
    )
  })
  do.call(bslib::layout_column_wrap, c(cards, list(
    width = "220px", fixed_width = TRUE, heights_equal = "row", fill = FALSE, fillable = FALSE,
    class = "project-grid"
  )))
}

validation_time <- function(value) {
  if (is.null(value)) {
    return("\u2014")
  }
  format(as.POSIXct(value, format = "%Y-%m-%dT%H:%M:%OS", tz = "UTC"),
    "%d %b %Y, %H:%M UTC",
    tz = "UTC"
  )
}

#' Pair a framework status dot/spinner with an accessible description.
#' @param status Validation status key.
#' @param show_label Whether to display the description alongside the indicator.
#' @param operation Operation named in the accessible description and tooltip.
#' @return Tags using Bootstrap colours and its reduced-motion-aware spinner.
#' @noRd
validation_indicator <- function(status, show_label = TRUE, operation = "Validation") {
  label <- switch(status,
    success = "Passed",
    warning = "Passed with warnings",
    invalid_data = "Invalid data",
    execution_error = "Error",
    running = "Validating",
    partial = "Partly validated",
    unavailable = "Not available",
    changed = "Inputs changed",
    "Not validated"
  )
  colour <- switch(status,
    success = "success",
    warning = "warning",
    partial = "warning",
    changed = "warning",
    invalid_data = "danger",
    execution_error = "danger",
    running = "primary",
    "body-tertiary"
  )
  shiny::tags$span(
    class = "d-inline-flex align-items-center gap-2",
    title = paste(operation, label, sep = ": "),
    shiny::tags$span(
      class = paste0(
        if (status == "running") "spinner-border spinner-border-sm " else "",
        "text-", colour
      ),
      "aria-hidden" = "true", if (status != "running") "\u25cf"
    ),
    shiny::tags$span(class = if (!show_label) "visually-hidden", label)
  )
}

#' Render expandable input folders and selectable files.
#' @param nodes Nested nodes from data_inventory().
#' @param ns Shiny module namespace.
#' @param selected Selected opaque file ID.
#' @return Escaped file/folder hierarchy, with symlinks labelled rather than traversed.
#' @noRd
data_tree_ui <- function(nodes, ns = identity, selected = NULL) {
  shiny::tags$ul(class = "list-group list-unstyled gap-1 ps-3 mb-1", lapply(nodes, function(node) {
    shiny::tags$li(
      if (node$directory) {
        shiny::tags$details(
          open = if (node$name == "inputs") NA,
          shiny::tags$summary(shiny::icon("folder", class = "me-2"), node$name, "/"),
          data_tree_ui(node$children, ns, selected)
        )
      } else {
        if (!is.null(node$id)) {
          shiny::tags$button(
            type = "button",
            class = paste(
              "list-group-item list-group-item-action rounded text-break",
              if (identical(node$id, selected)) "active"
            ),
            `aria-pressed` = if (identical(node$id, selected)) "true" else "false",
            title = paste(node$name, "·", node$size, "bytes · Click to preview"),
            # Both values are JSON-escaped, server-owned IDs; filenames never become code.
            onclick = sprintf(
              paste0(
                "this.closest('.shiny-html-output').querySelectorAll('button')",
                ".forEach(function(b){",
                "b.classList.remove('active');b.setAttribute('aria-pressed','false');});",
                "this.classList.add('active');this.setAttribute('aria-pressed','true');",
                "Shiny.setInputValue(%s, %s, {priority: 'event'})"
              ),
              jsonlite::toJSON(ns("file"), auto_unbox = TRUE),
              jsonlite::toJSON(node$id, auto_unbox = TRUE)
            ),
            shiny::icon("file", class = "me-2"), node$name
          )
        } else {
          shiny::tags$span(shiny::icon("link", class = "me-2"), node$name, " (link)")
        }
      }
    )
  }))
}
