# TODO

A handover for whoever works on laravel-d next (a person or another AI). Read [README.md](README.md) and [AGENTS.md](packages/setup/source/template/AGENTS.md) first.

## State today

- The framework (`source/laravel`), the project template (`packages/setup/source/template`), the examples and the docs all build and pass their tests.
- Tested live: PostgreSQL 17 with libpq 18 on Linux (Fedora), LDC 1.43. Not tested at all: Windows, macOS, DMD, and `dub init -t laravel-d` (the package is not published anywhere).
- Zero selective imports in our code (a rule: use `import std.json;`, never `import std.json : JSONValue;`). The vendored arsd files in `packages/server` are exempt.

## How to check your work

```sh
dub test                                          # Framework tests. Database tests are skipped without the variable below.
./scripts/laravel_helpers/build_all_examples      # Builds every example and runs the ones with unit tests.
./scripts/laravel_helpers/compile_times           # Compile times. Run before and after a change.
./scripts/laravel_helpers/update_template_manifest  # After adding or removing a file in the project template.
```

Database tests need PostgreSQL and libpq. Start a throwaway server (for example `docker run --rm -p 127.0.0.1:55432:5432 -e POSTGRES_PASSWORD=testpass -e POSTGRES_DB=laravel postgres:17-alpine`) and run
`LARAVEL_D_TEST_DATABASE_URL=postgres://postgres:testpass@127.0.0.1:55432/laravel dub test`.
Test a generated project by building `packages/setup` (`dub build`), running its `setup` binary in an empty folder, and changing the `laravel-d` dependency in that folder's `dub.json` to `{"path": "/path/to/laravel-d"}`.

## Rules we follow

- Style: [Kapendev style guide](https://github.com/Kapendev/joka/blob/main/STYLE_GUIDE_D.md) (camelCase, same-line braces, `///` docs). Keep names close to Laravel's where D allows.
- Compile times matter. Avoid `std.file`, `std.datetime`, `std.path`, `std.stdio`, `std.algorithm`, `std.string`, `std.uni`, `std.format`, `std.regex`, `std.process` and `std.functional.toDelegate` in the framework. Use `laravel/internal.d` instead. Check with `compile_times`.
- Names in `laravel/internal.d` must not match Phobos names (users import both). `import laravel;` must stay free of generic names.
- Values reach SQL only as parameters. Names and operators in the query builder are validated and quoted.
- Every behaviour change needs a test. Docs claims must be true: the TOUR's finished program is `examples/tour/bookmarks.d` and is run against a real database.

## What needs work (roughly by value)

1. **Windows and macOS.** The scripts (`scripts/*.bat`), the file helpers (`internal.d`), `randomBytes` (`support.d`) and the libpq loader (`bindings/libpq.d`) have Windows branches that were never run. Run everything on Windows and fix it. Same for macOS (libpq paths).
2. **Publish and test `dub init -t laravel-d`.** The README quick start assumes the package is on the DUB registry. Replace the `<repository-url>` placeholders in README.md and fill in the authors and copyright in the `dub.json` files (currently "The laravel-d authors").
3. **Password hashing.** Phobos has no bcrypt. Factories create an unusable random password. Needs argon2 or bcrypt, probably bindings to libsodium or a small pure-D implementation. Then real login (`Auth` only stores an id in the session today).
4. **`APP_KEY` is generated but never used.** Use it to sign (and later encrypt) cookies, or remove it.
5. **Queues and jobs.** The template has a `jobs` table migration but nothing uses it. Mail is missing too.
6. **Query builder and database.**
   - No joins, grouping or aggregates other than `count`. Rows are text only and are not mapped to structs (an optional `hydrate!T` helper would be nice, mind the compile time).
   - No connection pool (`PostgresConnection` is one shared connection that takes turns).
   - No `migrate:fresh`/`refresh`. Seeders and factories only build objects in memory unless the seeder inserts them.
   - Only PostgreSQL. A SQLite or MySQL driver would use the same `Driver` interface in `laravel/db.d` and need new grammar in `compileCreate`.
7. **Inertia.** Done: partial reloads, optional, always and deferred props. Missing: merge, once, scroll and live props, server-side rendering, `old()` input, rescued deferred props, nested dotted `only` paths (they select the whole top-level prop).
8. **HTTP server** (`server.d`). One request per connection, no keep-alive, no chunked bodies, no slow-client protection (a few idle connections can use up all workers), no TLS (use a reverse proxy). Static files are read whole on every request (no ETag, no range requests). Retrying on `EINTR` was a real fix: keep it when changing socket code.
9. **Sessions** are in memory only and are lost on restart. Add a database-backed store (the `sessions` table was dropped from the template).
10. **Broadcasting.** `Channels` and `routes/channels.d` only register authorizers. There is no transport.
11. **Inertia options are a process-wide global** (`__gshared current` in `inertia.d`). Two applications in one process share them. Move them into the `Application`.
12. **Template odds and ends.** `source/app/services/services.d` is an empty placeholder. `Config.key` is unused. The Welcome page still carries the frontend from the Go skeleton (React, Tailwind, Vite Plus).
13. **Nice to have.** More examples, a `make:migration` and a `make:seeder` generator, `route:cache`-like startup work is not needed (routes are plain runtime values), request-level rate limiting, file uploads (multipart bodies are not parsed), and DDOX docs checked in CI.

## Known behaviour worth remembering

- An environment variable that is set but empty counts as unset, so `.env` wins.
- Web routes require a CSRF token, even for JSON requests. API routes (`/api/...`) do not.
- `update` and `del` in the query builder refuse to run without a `where` unless `.unrestricted()` is called.
- A failed validation throws `ValidationException`. JSON clients get 422, everyone else is redirected back to the path of the `Referer` with the errors flashed.
- The CHEATSHEET and TOUR are hand written. When the public API changes, update them in the same change.
