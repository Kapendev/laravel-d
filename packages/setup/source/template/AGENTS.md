# laravel-d Application

A web app made with laravel-d, with an Inertia + React + TypeScript + Tailwind frontend.
The framework is a regular DUB dependency, so read its source (`laravel` package) before guessing APIs.
The names follow the [Kapendev style guide](https://github.com/Kapendev/joka/blob/main/STYLE_GUIDE_D.md):
camelCase functions and variables, PascalCase types, `///` documentation comments, same-line braces.

## Project Layout

- `source/main.d`: Entry point (`mixin runApp!options`).
- `source/app/bootstrap/app.d`: `options()` with routes, middleware, CORS, commands, schedule, listeners, migrations and the database driver.
- `source/app/routes/`: `web.d`, `api.d` (mounted under `/api`) and `channels.d`.
- `source/app/handlers/`: Request handlers, one module per resource, functions like `Response show(Request request)`.
- `source/app/`: `models`, `commands`, `events`, `listeners`, `services`, `http/middleware`, `config`.
- `source/database/`: Migrations, factories and seeders.
- `resources/js/pages/`: Inertia React pages. `resources/views/app.html`: Root template.
- `tests/feature/`: `unittest` blocks that use `newClient()` from `tests/app.d`.

## Commands

- Test: `dub test`. Run: `dub run`. Commands: `dub run -- <command>` (`list`, `route:list`, `migrate --pretend`, ...).
- Generators: `dub run -- make:handler Name`, `make:command Name`, `make:event Name`. Use them instead of writing boilerplate by hand.
- Frontend: `npm run types:check`, `npm run check`, `npm run build`.

## Conventions

- Match sibling files. Keep handlers small and resource-oriented (`show`, `store`, `update`, ...).
- Validate input with `request.validate([...rules...])` in handlers. A failed rule becomes a 422 JSON response or a redirect back with errors.
- Throw `HttpException(status)` or call `abort(status)` for HTTP errors. Error text is only shown when `APP_DEBUG` is true.
- Use plain imports (`import std.json;`), never selective ones (`import std.json : JSONValue;`). If two modules clash, qualify the call (`std.file.write(...)`) or use a renamed import (`import api = app.routes.api;`).
- Module names cannot be D keywords (`version`, `module`, ...).
- Module-level variables are thread-local in D. Use `__gshared` or `shared` for state that server threads read.
- Use `db.table("users")` (`import laravel.query;`) for queries, or `db.query(sql, params)` for your own SQL. Always pass values as parameters (`$1`, `$2`). Never build SQL from request input. `PostgresConnection` (`laravel.postgres`) is the connection.
- Write tests as `unittest` blocks against `TestClient`. Do not test framework behavior itself.
