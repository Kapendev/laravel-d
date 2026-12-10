# Examples

Small, single-file programs. Pick one, read the comments at the top and run it:

```sh
./scripts/run examples/basics/_003_routes.d     # scripts\run.bat on Windows
```

Or copy a file into the `source` folder of a project and use `dub run`.

> [!NOTE]
> Most examples start a server on `http://127.0.0.1:8000`. Run them with `list` as the argument to see their commands.
> Sessions live in memory, so restarting an example starts with empty sessions.

## Basics

| Example | Shows |
| --- | --- |
| [_001_hello](basics/_001_hello.d) | The structure of a program (`runApp`) |
| [_002_hi](basics/_002_hi.d) | The same, as short as possible (`runDemo`) |
| [_003_routes](basics/_003_routes.d) | Parameters, groups, named routes, fallback |
| [_004_json_api](basics/_004_json_api.d) | Reading and writing JSON |
| [_005_middleware](basics/_005_middleware.d) | Middleware on groups |
| [_006_sessions](basics/_006_sessions.d) | Sessions and flash data |
| [_007_events](basics/_007_events.d) | Events and listeners |
| [_008_commands](basics/_008_commands.d) | Console commands and the scheduler |
| [_009_migrations](basics/_009_migrations.d) | The schema builder |
| [_010_testing](basics/_010_testing.d) | The test client |
| [_011_validation](basics/_011_validation.d) | Validation rules, custom messages and error responses |
| [_012_postgres](basics/_012_postgres.d) | PostgreSQL: migrations, parameters and error codes (needs a server) |
| [_013_inertia](basics/_013_inertia.d) | Inertia lazy props: optional, always and deferred props, and partial reloads |

## Tour

| Example | Shows |
| --- | --- |
| [bookmarks](tour/bookmarks.d) | The finished program of [TOUR.md](../TOUR.md): a bookmarks API with PostgreSQL, validation, a token guard, a command and tests |
