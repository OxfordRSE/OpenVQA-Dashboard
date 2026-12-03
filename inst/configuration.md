# Dashboard configuration

Configure the dashboard's local settings, OpenVQA installation and project
collection before launching. The dashboard browses projects and assessments and
runs validation on source inputs, saving JSON reports in each source project.

## Configuration files

| File | Purpose | Committed? |
| --- | --- | --- |
| `inst/default-config.yaml` | Shared application defaults, including host and port | Yes |
| Root `config-template.yaml` | Template for installation paths and named profiles | Yes |
| Root `config.yaml` | Your installation settings | No |

From the source repository root, create your local file once:

```sh
cp config-template.yaml config.yaml
```

Keep the template rather than renaming it. On later launches, use your existing
`config.yaml`. The app never rewrites it, and ordinary Git updates leave it
untouched. Restart the app after editing settings.

The template contains these installation settings:

```yaml
default:
  openvqa_dir: null
  projects_dir: null
  theme_file: "themes/default.yml"

development:
  shiny:
    autoreload: true
  openvqa_dir: "../OpenVQA"
  projects_dir: "../OpenVQA/data"

production:
  openvqa_dir: "/opt/OpenVQA"
  projects_dir: "/srv/openvqa-projects"
```

Replace the examples with your own paths. For a hosted dashboard, the server
administrator supplies the configuration.

## Installation paths and themes

`openvqa_dir` identifies the separately installed OpenVQA backend code.
`projects_dir` identifies the collection of project folders. They can live
independently. Leave either setting null to see setup instructions while
developing the interface. OpenVQA has its own dependencies and `rv sync`.

Relative installation paths resolve against the selected settings file's
directory, including when that file is outside the repository. For example,
`../OpenVQA/data` in the dashboard root's `config.yaml` selects the neighbouring
checkout's data collection. Absolute paths and `~` are supported. The dashboard
does not change the process working directory to resolve paths.

`theme_file` selects a readable brand YAML file with any filename. The source
template selects the neutral `themes/default.yml`; choose your local colourway
in `config.yaml`. Theme paths use the same resolution rule as installation
paths. Set `theme_file: null` to disable branding and use Bootstrap defaults.
The source checkout's `themes/README.md` explains customisation.

Organisation-specific themes and local configuration belong in ignored files.
The source `themes/` directory is excluded from package builds: installed-package
users must supply their own theme file or set `theme_file: null`.

## Profiles and precedence

The app loads shared defaults, resolves the selected user profile, then applies
user values. User values take precedence, including explicit nulls. Omitted
settings retain their shared defaults. For example, `shiny: {port: 8001}` in
a user profile changes the port while retaining the shared host.

`default` is the base user profile; other profiles inherit from it. The named launchers
select their profiles automatically, overriding any inherited `R_CONFIG_ACTIVE` value:

```sh
Rscript dev/run_dev.R # development profile, source package and automatic reload
Rscript run_prod.R    # production profile, source package and no automatic reload
```

Or start development from an R console at the repository root:

```r
source("dev/run_dev.R")
```

Both scripts restore the caller's environment/profile and R options when they finish.
Both scripts load the checked-out package with `pkgload`; run them from the repository
root after `rv sync`, with `config.yaml` configured. The production script also disables
automatic browser opening. Production hosting/service management is separate from
these scripts.

Direct calls to `openvqadashboard::run_app()` still select profiles with `R_CONFIG_ACTIVE`
and use `default` when it is unset. The shared host and port are `127.0.0.1:8000` unless
overridden.

The source launcher reads `shiny.autoreload` from the YAML `shiny` section. The
template enables it in `development`; shared defaults disable it. Launch with the
commands above to automatically reload browser sessions after R, HTML, JS and CSS
edits. The root `app.R` entry point reloads the package with `pkgload::load_all()`;
`R/_disable_autoload.R` prevents Shiny from separately sourcing package files as helpers.
Shiny uses the development dependency `watcher` for event-driven file notifications
without restarting the R process. Install development dependencies with `rv sync`. Reloading resets session selections and cancels running
validation. Restart the launcher after changing configuration; YAML files are not
watched by default. Installed-package `run_app()` launches do not reload source files.

## Launching from R and installed packages

Both launch scripts load source code with `pkgload`; they do not require package
installation or documentation generation. Open the local URL printed by Shiny
and stop the server with Ctrl+C.

Installing a versioned package is an alternative deployment method. The current
`DESCRIPTION` needs a maintainer role and email before R will install it; this does
not prevent either source launcher from running.

The exported `run_app()` requires a user configuration file, defaulting to
`config.yaml` in the working directory. Missing configuration produces an error
with setup instructions. To use another file with an installed package:

```r
app <- openvqadashboard::run_app(config_file = "/absolute/path/to/config.yaml")
print(app)
```

Installed packages include shared defaults and this guide. Create your own
settings file using the YAML example above, adapting the theme path as described
earlier. The guide is available at:

```r
system.file("configuration.md", package = "openvqadashboard")
```

Explicit Shiny launch options, such as
`openvqadashboard::run_app(options = list(port = 8001))`, override the merged
Shiny settings. Installation paths and theme selection remain in the user file.
See `?openvqadashboard::run_app` for the launcher arguments.

## Project collection

The backend check requires readable `validate.R`, `analyse.R` and `VERSION`
files. The displayed version comes from `VERSION`. This establishes filesystem
connectivity; it does not load backend code or check analysis dependencies.

Project discovery expects:

```text
projects_dir/
  project_name/
    params.yaml          # Optional scientific settings
    assessment_name/
      inputs/            # Required for discovery; files are not validated
```

Only immediate project folders containing at least one immediate assessment
with an `inputs/` directory qualify. Results, figures and logs are optional.
Discovery does not search deeper. Folder names supply the labels, sorted
deterministically, including structurally matching hidden and backup folders.
Symlinks escaping the collection are excluded; server selections are checked
against the catalogue and current filesystem before use.

Open a project card by clicking it or using Tab followed by Enter or Space.
Choose an assessment from the sidebar's native radio controls. Project overview
clears that selection while keeping the project open. Back to projects returns
to the grid; switching projects also clears the assessment selection.
Selections belong to the current browser session. The sidebar also shows the
collection path, software versions and backend connectivity.

An inputs directory being found does not mean that its data passed validation.
Scientific settings remain in OpenVQA's `params.yaml`; validation does not edit inputs.

Use **Validate project** or select an assessment and use **Validate assessment**.
The dashboard invokes `Rscript validate.R --project-root <source-project> --report
<pending-json>`, adding `--assessment <name>` for a selected assessment. The process
starts in `openvqa_dir`, clearing dashboard library/startup overrides so OpenVQA's
own `.Rprofile` and dependencies apply. Install them separately. OpenVQA main
supports the B1 version-0.1 contract documented in its `docs/run-reports.md`.

OpenVQA owns the schema at `schema/run-report.schema.json` in that checkout. The dashboard
explicitly supports report format `0.1`, independently of either application's release
number. Before execution it checks the schema's run and collection version declarations;
when reading reports it checks their version, validates against the backend schema, then
checks project/assessment scope. The schema is checked again after execution before
publication. Missing, malformed or unsupported schemas stop validation with an explanatory
message. Existing JSON is retained; incompatibility never triggers an automatic rerun.
Saved reports cannot be fully validated while the backend schema is unavailable. A newer
schema may also reject older reports even when the dashboard recognises their version;
use a compatible checkout or update the dashboard rather than editing the version field.

The saved file is `<project>/validation-report.json`. With an existing report,
selected-assessment runs use `--update-report`; whole-project runs use `--overwrite`.
The original JSON is retained and only the pending JSON is staged in that same
project directory. Inputs are used in place. After exit, the dashboard checks schema,
version, scope, unchanged retained assessments and the invocation's exit status.
It then publishes the checked report under OpenVQA's publication lock, refusing to
replace a saved file that changed during the run.

**Cancel validation** replaces the main validation action immediately. Cancellation
or session end stops the child and discards pending JSON, leaving the previous saved
report and its displayed results intact. No input snapshots or private project copies
are made. Saved JSON survives browser sessions and dashboard restarts. A report from
one assessment leaves every other assessment's stored evidence untouched. The saved
file keeps the latest attempt per assessment, including failed attempts, rather than
a full history or separate last success.

Overview shows assessment statuses and completion times. Project cards show validation
and analysis dots with accessible labels/tooltips; analysis remains unavailable.
A spinner indicates validation in progress. The Validation tab shows grouped checks
and a JSON download; Validate/Cancel controls are inside this tab. Activity shows session
logs. Analysis, Results and Figures have one-line placeholders for future analysis runs,
CSV/Excel outputs, and interactive Plotly figures/downloads. The header's Project settings
button opens a placeholder for editing project params.yaml; no settings are read or saved.
Warnings/errors are listed explicitly, with coloured check rows and text labels.
Successful reports whose top-level CSV names/bytes changed show **Inputs changed**.
Settings, validator-code and runtime freshness remain unchecked.
Reload or reopen a project to pick up external report changes; there is no live watcher.

Only this standard report filename is loaded; existing files such as `report.json`
are not migrated or overwritten. Incompatible saved reports can be regenerated with
whole-project validation. Unrelated/corrupt JSON and report symlinks are refused.
Abruptly terminating R may leave pending JSON or a lock; confirm its writer has ended
before removing it. Source project scanning follows the backend's rules: `raw/` is
excluded and other immediate subdirectories are assessed, including those without inputs.

## Data transfers

The Inputs tab lists only the selected assessment's `inputs/` directory. Project views
require an assessment selection first. Controls are on the left, with clickable files
and a read-only preview on the right. CSV files up to 10 MB show column headers, the first
ten rows and total record/column counts; other files can still be downloaded. Hovering
shows filename and size. Expandable native HTML folders need no additional tree package.
The tree shows up to 1,000 entries, labels links without traversing them, and resolves
selected files again before previews/downloads. Downloads preserve original bytes.
**Refresh file list**, beside the inputs heading, reloads the directory and evidence status.
Select multiple entries in **Files to download** for a single `inputs.tar.gz` archive;
single-file downloads remain unchanged. Preview clicks do not change this selection.

Choose an assessment before staging CSVs from a project view. Uploads only target its
top-level `inputs/` directory, using a simple filename with a lowercase `.csv` extension.
Staging checks CSV syntax, consistent row lengths and unique non-empty column names.
The multi-file chooser shows staged filenames, row/column counts and whether existing
files will be replaced below Browse. Duplicate filenames reject the selection.
**Apply uploads** explicitly publishes the reviewed bytes. Format checks are
not scientific validation; run OpenVQA after applying. Input-byte change indicators use
B1's CSV manifest without rewriting saved outcomes.

Apply is blocked during validation and checks all selected targets for changes since
staging before saving. Files publish individually: if a later save fails, already-saved
files are reported and remaining files stay staged. A failed file retains its previous
contents. Discard, scope changes and session end remove
pending uploads; applying does not create an input backup. Download originals first
if needed. Archive imports, directory uploads, scientific prevalidation and undo/history
are not implemented. Shiny's existing upload-size limit applies.

## Troubleshooting

- **Missing configuration:** create `config.yaml` once or pass its path to
  `run_app(config_file = ...)`.
- **Setup instructions:** check that installation paths are set in the active
  profile. The launch scripts select development/production automatically; direct
  `run_app()` calls use `R_CONFIG_ACTIVE` for named profiles.
- **Unavailable backend or collection:** check directory paths, read/traversal
  permissions and the required backend files. Unreadable directories produce
  an unavailable status rather than an empty result.
- **Empty collection:** compare the directory layout with the example above.
  A project needs at least one immediate assessment with `inputs/`.
- **Folders changed while browsing:** reload the browser to rescan. Restart the
  app after configuration changes.
- **Validation execution/report error:** inspect stdout/stderr in Activity → Console output.
  Check OpenVQA's dependency setup and supported report version. A missing,
  malformed or incompatible report cannot establish success, even with exit 0.
- **Port occupied:** stop the other server or set, for example,
  `shiny: {port: 8001}` in your user profile. An explicit null port requests
  Shiny's automatic port.
- **Unexpected theme:** check `theme_file` in the active profile and the URL's
  port. Restart after changing the theme. Unreadable files fail configuration
  checks; invalid brand YAML is reported when the interface renders.
