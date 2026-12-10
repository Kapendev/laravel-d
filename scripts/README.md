# Scripts

Helpers for working on laravel-d without DUB.
They need a D compiler (`ldc2` or `dmd`) on your path. The `.bat` files are for Windows, the others for any POSIX shell.

| Script | What it does |
| --- | --- |
| `run` / `run.bat` | Builds and runs a single-file program, for example `./scripts/run examples/basics/_001_hello.d`. Pass a compiler as the second argument and program arguments after `--`. |
| `laravel_helpers/build_all_examples` (`.bat`) | Builds every example and runs the testing one. This is what CI runs. |
| `laravel_helpers/compile_times` | Prints how long the framework and a new project take to compile. Run it before and after a change. POSIX shell only. |
| `laravel_helpers/update_template_manifest` (`.bat`) | Updates the file list that `laravel-d:setup` embeds. Run it after adding a file to the project template. |

> [!NOTE]
> The `.bat` scripts have not been run on a real Windows machine yet. If one misbehaves, please open an issue.
