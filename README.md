# OpenVQA Dashboard

A Shiny interface for browsing local OpenVQA projects and assessments, built
with bslib and a golem launcher. The R package is `openvqadashboard`.

The current dashboard is read-only: it discovers projects and assessments and
checks backend connectivity. Validation runs, analyses and result exploration
are planned; they are not yet available from the interface.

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

The script selects the `development` profile automatically. For production, launch
an installed dashboard package using the `production` profile:

```sh
Rscript run_prod.R
```

The production launcher disables autoreload and automatic browser opening. It expects
`openvqadashboard` to be installed in the active R library and a configured production
profile in `config.yaml`; it does not use `pkgload` or the development entry point.
The package currently needs a maintainer role and email in `DESCRIPTION` before R
will install it; complete that metadata before using the production launcher.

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
