# Contributing to OpenVQA Dashboard

## Development setup

From the repository root, run `rv sync` and create `config.yaml` from
`config-template.yaml` if it does not already exist. Configure your local paths
and theme using the [configuration guide](inst/configuration.md).

Launch development with `Rscript dev/run_dev.R` (selects the development profile), or use `source("dev/run_dev.R")` from an R
console in the repository root. The script sources the application directly;
package installation and documentation generation are not required for this
development workflow.

Stop every server you start after testing, including alternate-port/theme
previews, and verify that its port is released. Use the configured local theme
for normal previews and preserve the user's `config.yaml`.

## Project structure

| Location | Responsibility |
| --- | --- |
| `R/app_ui.R` | Layout and controls |
| `R/app_server.R` | Session state and navigation |
| `R/app_config.R` | Configuration loading, merging and validation |
| `R/local_projects.R` | Read-only backend checks, discovery and selection validation |
| `R/run_app.R` | Exported application launcher |
| `dev/run_dev.R` | Development profile and source-package entry point |
| `run_prod.R` | Production profile and source-package entry point |
| `tests/testthat/` | Automated tests and temporary fixtures |
| `rproject.toml`, `rv.lock` | Dependencies managed by rv |
| `DESCRIPTION`, `NAMESPACE`, `man/` | R package metadata and help |

Keep scientific calculations in OpenVQA, using a separate R process when
integrating analysis execution. Introduce Shiny modules when a section needs
independent state or reuse. Repository coding conventions are in
[AGENTS.md](AGENTS.md).

## Dependencies and package documentation

Add a dependency with `rv add <package>` and declare it in `DESCRIPTION` as well:
runtime packages belong in `Imports`, test/development packages in `Suggests`.
Commit dependency configuration and lock-file changes together.

Keep exported function documentation in `man/` consistent with the roxygen
comments in `R/`. Before distributing the package, complete maintainer
name/email and license metadata in `DESCRIPTION`.

The configuration guide under `inst/` ships with installed packages. Contributor
instructions, planning files, local settings, themes and mockups are source-only;
their package exclusions are maintained in [.Rbuildignore](.Rbuildignore).

## Formatting and lint

Use styler's default tidyverse style and lintr's default checks with a
100-character line limit. Lintr's indentation check is disabled so styler owns
indentation. Package calls remain namespace-qualified as described in AGENTS.md.

After `rv sync`, install the
[pre-commit framework](https://pre-commit.com/#installation) if needed, then
enable the hook once per clone:

```sh
pre-commit install
```

The hooks format and lint staged `.R`, `.r` and `.Rprofile` files using the
project environment. Generated `rv/` files are excluded. If formatting changes
files, review and stage them before retrying the commit. Fix lint findings
manually. Run the hooks over all tracked R files with:

```sh
pre-commit run --all-files
```

Configuration lives in [.pre-commit-config.yaml](.pre-commit-config.yaml) and
[.lintr](.lintr). Formatting and lint do not replace functional tests.

## Tests and visual checks

Run the testthat suite from the repository root:

```sh
Rscript -e 'testthat::test_local()'
```

Tests use temporary fixtures and leave local configuration and scientific data
untouched. They must run without an OpenVQA installation or private data.
Keep scientific correctness tests in OpenVQA; test the dashboard's validation
and integration boundaries here.

For visible UI changes, inspect the affected controls and outputs in both the
neutral and configured local colourways. Prioritise laptop and PC layouts,
check keyboard navigation and record screenshots. Stop test servers afterwards.

## Continuous integration

[The workflow](.github/workflows/tests.yml) runs tests on Ubuntu, macOS and
Windows, with a separate Ubuntu style/lint job. It runs for pull requests,
pushes to `main` and manual requests.

[The reusable setup action](.github/actions/setup-r-environment/action.yml)
defines tool versions, restores the environment-specific library cache and runs
`rv sync --locked`. CI fails if synchronization would change the lock. The
test job checks that `.Rprofile` activated the project library before loading
the package from source. CI needs neither `config.yaml` nor OpenVQA.

## Changes and planning

Use concise imperative commit subjects. Describe the behaviour changed and its
validation in pull requests, include screenshots for visible changes and link
an issue when applicable.

[plan.md](plan.md) is the active implementation roadmap.
[Integration decisions](dev/planning/integration-decisions.md) explain the design
rationale and unresolved questions; keep phase status and acceptance criteria
in the plan.

## Report contract compatibility

OpenVQA owns `schema/run-report.schema.json`; do not copy it into this package.
The dashboard's supported report formats are listed in `check_validation_version()`.
The current supported schema layout declares the same format in
`definitions.commonReport.properties.report_version.const` and
`definitions.collectionReport.properties.report_version.const`. A changed layout requires
an explicit reader update. Schema titles and backend package versions are not compatibility
signals.

For local integration tests, set `OPENVQA_TEST_BACKEND` to an OpenVQA checkout, then run
`Rscript -e 'testthat::test_local()'`. Tests default to a sibling `../OpenVQA` checkout.
They copy its schema into disposable fake backends; only those temporary copies are edited.
The backend's scientific scripts are not executed by these tests. A missing checkout is a
setup error, rather than a silently skipped compatibility check.

CI checks out OpenVQA revision `b4678f7320987f33664fcbfe83713e3fe2c1006d` and uses its
schema on Linux, macOS and Windows. To update compatibility:

1. Review OpenVQA's report-contract changes and update the CI revision pin deliberately.
2. Update representative report fixtures and reader/rendering tests for affected behaviour.
3. Add a new supported format only after its reader, rendering and lifecycle tests pass.
4. Document supported/dropped formats in the configuration guide and PR description.

Report format versions are independent of application releases. Breaking field/type,
outcome or semantic changes require a new format version in OpenVQA. Additive changes may
retain a version only when existing consumers remain compatible. Coordinate that policy
in OpenVQA's contract documentation when making upstream changes. Do not broaden support
through version ranges or by automatically trusting the latest backend schema. Older
formats needing different schemas require backend-owned versioned schemas; historical
schema selection is not currently implemented.
