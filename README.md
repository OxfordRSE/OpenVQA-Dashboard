# OpenVQA Dashboard

A Shiny interface for browsing local OpenVQA projects and assessments, built
with bslib and a golem launcher. The R package is `openvqadashboard`.

The dashboard discovers local projects and assessments and runs OpenVQA validation
on source inputs and saves JSON reports in each project. Analysis and result
exploration are planned.

## Run locally

For first-time setup, from the repository root:

```sh
rv sync
cp config-template.yaml config.yaml
# Edit config.yaml with your installation paths and theme.
Rscript dev/run_dev.R
```

Set `openvqa_dir` to your separately installed OpenVQA checkout and `projects_dir`
to your project collection. Select your colourway with `theme_file`. Relative
paths resolve against the configuration file's directory.

Copy the template only once. For later development launches, keep your existing
`config.yaml` and run:

```sh
Rscript dev/run_dev.R
```

The script selects the `development` profile automatically. To launch the checkout
with the `production` profile:

```sh
Rscript run_prod.R
```

Both launchers load the checked-out package with `pkgload`; installation is not required.
Run them from the repository root after `rv sync` and configure `config.yaml`.
The production launcher disables autoreload and automatic browser opening.

The development profile enables `shiny: {autoreload: true}`. Saving R, HTML, JS or CSS
files automatically reloads browser sessions, including updated code in `R/`, while
the R process stays running. The development entry point uses `pkgload` to reload
package namespaces and Shiny uses `watcher` for event-driven file notifications.
Reloading resets selections and cancels session-owned
validation runs. Other profiles default to autoreload off. This applies to the source
launcher above; restart once after changing this setting.

Open the URL printed by Shiny, normally `http://127.0.0.1:8000`. Stop the server with Ctrl+C.

## Guides

- [Configuration](inst/configuration.md): installation paths, profiles, project
  layout, installed-package usage and troubleshooting.
- [Themes](themes/README.md): custom colourways and local branding.
- [Contributing](CONTRIBUTING.md): development setup, tests, formatting and CI.

## Validation

Open a project and choose **Validate project**, or select an assessment and choose
**Validate assessment**. OpenVQA runs asynchronously against the source project
under **Project source**, using its own checkout's startup files and dependencies.
B1 reporting with report version **0.1** is required (see its `docs/run-reports.md`).
Reports are checked against `schema/run-report.schema.json` in the configured OpenVQA
checkout; the dashboard does not bundle a schema. An accessible, compatible checkout
is required to validate saved reports. Unsupported formats or unavailable schemas show
an explanatory message and leave saved reports intact.

Reports are saved as `<project>/validation-report.json` and loaded when browsing,
including after restarting the dashboard. Project validation replaces that report;
assessment validation uses `--update-report` to preserve every other assessment's
checks, outcomes and timestamps. The file stores the latest attempt per assessment,
not a full history. Other JSON files, including `report.json`, are left alone.

**Cancel validation** immediately replaces the validation button while running.
Only the pending JSON is staged beside the saved report; input data is never copied.
Cancelling discards that pending report and restores the previous results on screen.
Closing the session stops pending work and retains the saved report. A concurrent
change to the saved file prevents replacement rather than losing another writer's work.

The workspace contains Overview and Validation tabs. Project assessment sections collapse;
selected assessments display directly. Warnings/errors are listed above the check tables,
whose rows use distinct colours and text labels. Warnings remain non-blocking and skipped
or unrun stages stay visible.

Only one run executes per browser session. Abrupt termination may leave a pending
JSON or lock file in the source project. Project validation follows OpenVQA's normal
discovery rules: `raw/` is excluded and other immediate subdirectories are assessed.

The Activity tab shows validation progress and captured stdout/stderr under Console output.
Use it to diagnose backend execution or report errors.

Project cards show validation and reserved analysis status dots with accessible labels
and tooltips. Analysis remains unavailable; a spinner identifies running validation.

## Inputs browser

The Inputs tab shows one assessment's `inputs/` directory. Project views require an
assessment selection first. Controls sit on the left, with an expandable file tree and
read-only preview on the right. Links are labelled and never traversed; trees are limited
to 1,000 entries. Refresh file list rescans the directory.

Click a CSV to preview its headers, first ten rows and total row/column counts. Previews
are limited to 10 MB. Hovering shows the filename and size. Choose downloads independently
of preview selection: one file downloads unchanged; several download as `inputs.tar.gz`,
preserving paths relative to `inputs/`.

Successful saved evidence shows **Inputs changed** when current top-level CSV names or
bytes differ from the saved manifest, including additions and removals. Reopen a project
or use Inputs → Refresh file list after external edits. Settings, validator code and
runtime freshness are not checked. Saved outcomes are not rewritten by this comparison.

## Staged CSV uploads

Browse CSV files stages multiple files for the selected assessment's top-level `inputs/`
directory. Filenames must be simple names ending in lowercase `.csv`. Staging checks
consistent row lengths and unique, non-empty column names, then displays filenames,
dimensions and whether existing inputs will be replaced. It does not establish scientific
validity; run OpenVQA validation after applying.

Apply uploads explicitly writes the reviewed files. Applying is blocked during validation
and rejects known concurrent edits before changing any selected file. Files save
individually: a later failure identifies files already saved and leaves remaining files
staged for review or retry. Discard, scope changes and session end clean up staged copies.
Uploads do not create backups; download originals first if needed. Archive imports,
directory uploads and undo/history are not implemented. Shiny's upload-size limit applies.

## Workspace navigation and planned tools

Project settings opens a placeholder for the project's `params.yaml` editor.
Analysis, Results and Figures tabs contain one-line hints for future analysis execution,
CSV/Excel output browsing and interactive Plotly figures/downloads. These features are
not implemented yet.

Sidebar items use outlined buttons with theme-based hover and selected states.

Project cards are capped at 220 pixels and wrap across rows.
