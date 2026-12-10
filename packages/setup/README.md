# Setup

A helper script that creates a new laravel-d project in the current folder.
Files that already exist are never overwritten, except for `dub.json` on the first run.

## Usage

* With DUB: `dub run laravel-d:setup`
* Without DUB: `ldc2 -J=source -run source/app.d`

`dub init -t laravel-d` creates a new project and runs the setup for you.
Add `-- api` after the command to skip the frontend files.

## Template

The `source/template` folder holds the files of a new project.
The list in `source/template/manifest.txt` decides which files are embedded in the executable.
Run `scripts/laravel_helpers/update_template_manifest` after adding or removing a file.
