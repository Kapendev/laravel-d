# laravel-d

[![License](https://img.shields.io/github/license/Kapendev/laravel-d)](LICENSE)

Repository: https://github.com/Kapendev/laravel-d

*Laravel's manners, D's speed.*

laravel-d is a small web framework for the [D programming language](https://dlang.org/) that tries to feel like Laravel:
routes you can read out loud, middleware, sessions, a `make:` command for everything, Inertia on the front.
It is a ground-up port of the idea, not of the code. It takes its cue from [laravel/go](https://github.com/laravel/go) and [laravel/rust](https://github.com/laravel/rust), and it is **not** an official Laravel project.

The framework only needs D's standard library, so it builds with DUB, `ldc2` or `dmd`.

## A request, end to end

```d
import laravel;

void routes(Router route) {
    route.get("/hello/{name}", (Request request) {
        return Response.json(props("message", "Hello, " ~ request.param("name") ~ "!"));
    }).named("hello");
}

mixin runDemo!routes;
```

And the test for it, which needs no server:

```d
// `options()` is the function you give to `runApp`.
unittest {
    auto client = new TestClient(createTestApplication(options()));
    client.getJson("/hello/Ada").assertOk().assertJson(props("message", "Hello, Ada!"));
}
```

## If you know Laravel

| Laravel | laravel-d |
| --- | --- |
| `Route::get('/users/{id}', ...)` | `route.get("/users/{id}", ...)` |
| `->name('users.show')` | `.named("users.show")` |
| `$request->input('name')` | `request.input("name")` |
| `response()->json([...])` | `Response.json(props(...))` |
| `abort(404)` | `abort(404)` |
| `session()->flash('status', 'Saved')` | `sessionOf(request).flash("status", "Saved")` |
| `Event::dispatch(new Shipped)` | `app.events.dispatch(new Shipped)` |
| `$schedule->command('x')->dailyAt('09:30')` | `schedule.command("x").dailyAt("09:30")` |
| `Schema::create('posts', ...)` | `schema.create("posts", ...)` |
| `php artisan serve` | `dub run` (or `./app serve`) |
| `php artisan make:controller` | `./app make:handler Posts` |
| `$this->get('/')->assertOk()` | `client.get("/").assertOk()` |

## Getting started

```sh
dub init -t laravel-d        # Creates the project and runs laravel-d:setup.
cp .env.example .env
dub run -- key:generate
dub run                      # http://127.0.0.1:8000
dub run -- migrate           # Needs PostgreSQL and libpq, see below.
```

The compiled program is your `artisan`. Run `dub run -- <command>` (or `./app <command>` after a build):

| Command | What it does |
| --- | --- |
| `serve` | Starts the server (`--host=`, `--port=`, `--workers=`). It is also what runs when you give no command. |
| `about` | Shows the version, environment, compiler and counts of routes, commands and migrations. |
| `route:list` | Lists the routes. |
| `make:handler Posts` | Creates `source/app/handlers/posts.d` with `index`, `show`, `store`, `update` and `destroy`, and tells you how to register it. |
| `make:command SendReport` | Creates a console command. |
| `make:event OrderShipped` | Creates an event class. |
| `migrate` | Runs the pending migrations on PostgreSQL, each in its own transaction. `--pretend` prints the SQL instead. |
| `migrate:status` | Shows which migrations have run. |
| `migrate:rollback` | Undoes the last batch of migrations (`--step=2` for more). `migrate:reset` undoes all of them. |
| `db:seed` | Runs the seeders (`--class=users` for one). |
| `schedule:run` | Runs the due scheduled tasks. Call it every minute from cron. |
| `key:generate` | Writes a new `APP_KEY` to `.env`. |

The frontend is Inertia v3 with React, TypeScript and Tailwind, the same stack as the Go and Rust skeletons.
It needs [Node.js](https://nodejs.org/):

```sh
npm install
npm run build        # or `npm run dev` for hot reloading
```

Run the tests with `dub test`. Add `-- api` to `dub init -t laravel-d` if you want a project without the frontend.

## What is inside

- Routing with parameters, groups, named routes, fallbacks and a middleware pipeline
- A threaded HTTP/1.1 server with static files and a `/up` health check
- Sessions, CSRF protection, CORS and a session auth guard
- Validation with Laravel's rule strings (`"required|email|max:255"`), 422 JSON errors, and redirect-back errors for Inertia forms
- Inertia adapter with Vite dev and build support, partial reloads, and optional, always and deferred props
- Console commands, generators and a scheduler
- Events
- PostgreSQL: a schema builder, transactional migrations with rollback, seeders, a query builder, and a connection with parameterized queries. The client library (libpq) is loaded when the program runs, so you only need it installed if you use the database
- Models with `@Hidden` fields, factories and a fake data generator
- A test client that talks to the application directly

## What is not (yet)

Honesty first:

- **PostgreSQL is the only database, and there is no ORM.** The query builder has no joins or grouping yet (use `PostgresConnection.query` with your own SQL for those), values come back as text, and rows are not mapped to structs.
- **Inertia is partly done.** Pages, shared props, validation errors, partial reloads and optional, always and deferred props work. Merge props, once props, infinite scroll and server-side rendering do not, and `old()` input is not kept.
- **No password hashing**, queues or mail. Factories create an unusable random password.
- **`APP_KEY` is generated but not used yet.** It is reserved for signing and encrypting cookies.
- **Sessions are in memory** and disappear when the server restarts. Requests of one visitor run one after another, so a session never changes under your feet.
- **No HTTPS.** Put Caddy or nginx in front.
- The server handles one request per connection with a pool of threads and has no protection against slow clients. It suits development and small apps, so keep it behind a proxy.
- Static files are read from disk on every request, without ETags or range requests.
- Windows: the code is written to be portable and the scripts exist, but none of it has run on a real Windows machine.

## PostgreSQL

Set `DATABASE_URL` in `.env` and install the libpq client library (`apt install libpq5`, `dnf install libpq`, `brew install libpq`).
The library is found when the program runs, so a project that never touches the database does not need it.

```d
import laravel;
import laravel.query;

auto db = new PostgresConnection(app.env.get("DATABASE_URL"));

// The query builder. Values become parameters, and names and operators are checked and quoted.
auto ada = db.table("users").where("email", email).first();
auto adults = db.table("users").where("age", ">=", "18").orderBy("name").limit(10).get();
auto id = db.table("users").insertGetId(["name": "Ada", "email": email]);

// Your own SQL, with parameters.
auto found = db.query("select id, name from users where email = $1", [email]);

db.transaction((PostgresConnection c) {
    c.execute("update accounts set balance = balance - $1 where id = $2", ["10", "1"]);
});
```

`update` and `del` refuse to run without a `where`, unless you say `.unrestricted()`.
Errors are `PostgresException`s with the SQLSTATE code (`23505` is a duplicate key). One connection can be shared by all requests: calls take turns, so it is safe, but it is not a pool.
The bindings are in [source/laravel/bindings](source/laravel/bindings). See [the example](examples/basics/_012_postgres.d), and [the tour](TOUR.md), which builds a whole API on it.

## Compile times

D compiles fast, and the framework tries not to waste that. There is no compile-time code generation: routes, validation rules and migrations are plain runtime values, and the only templates are small ones (`props`, `Router.get`, `serialize`).
The usual slow spots are avoided on purpose. `std.file` (which imports all of `std.datetime`), `std.path`, `std.stdio`, `std.algorithm`, `std.string`, `std.uni`, `std.format`, `std.regex`, `std.process` and `std.functional.toDelegate` are not used by the framework, and small tested helpers in `laravel/internal.d` stand in for them. `import laravel;` costs about 0.12 s, and most of that is `std.json`.

On the machine this was written on (LDC 1.43):

| What | Time |
| --- | --- |
| The framework, debug build (compiled once, DUB caches it) | about 0.9 s |
| The framework, release build | about 4 s |
| A new project's own code, debug build | about 0.3 s |
| `import laravel;` in a file | about 0.12 s, which is mostly `std.json` |

Run `./scripts/laravel_helpers/compile_times` to measure your own machine before and after a change.

## Without DUB

DUB is optional. The scripts in [scripts](scripts/) build with a plain compiler:

```sh
./scripts/run examples/basics/_001_hello.d              # Linux and macOS
scripts\run.bat examples\basics\_001_hello.d            # Windows
```

Or call the compiler yourself:

```sh
ldc2 -I=source hello.d $(find source -name '*.d')
```

The Windows scripts have not been tried on a real Windows machine yet.

## Learning more

- [examples](examples/): Small programs, from hello world to PostgreSQL, and the finished tour.
- [TOUR.md](TOUR.md): Builds a small bookmarks API step by step: routes, validation, PostgreSQL, middleware, a command and tests.
- [CHEATSHEET.md](CHEATSHEET.md): What you would write in Laravel, and what you write here.
- `dub run -b ddox` builds browsable documentation with [DDOX](https://github.com/dlang/ddox).

## Packages

- [laravel-d:setup](packages/setup): Creates a new project in the current folder. It carries the project template.
- [laravel-d:server](packages/server): Serves a folder of static files (`dub run laravel-d:server -- [port] [folder]`). It vendors [arsd](https://github.com/adamdruppe/arsd) in the same way [Parin](https://github.com/Kapendev/parin) does.

## Project layout

```
source/laravel/        The framework (this is the DUB library)
source/laravel/bindings/  Hand made bindings to C libraries (libpq)
examples/              Single-file examples
packages/              setup (the project template) and server
scripts/               Build helpers for people without DUB
```

A generated project has `source/main.d`, `source/app/` (routes, handlers, models, commands, events, listeners), `source/database/`, `resources/` and `tests/`.

## Style

Imports are always plain (`import std.json;`), never selective (`import std.json : JSONValue;`). Whole-module imports read the same everywhere, and the framework keeps its own helper names away from Phobos so they cannot clash.
The code follows the [Kapendev style guide](https://github.com/Kapendev/joka/blob/main/STYLE_GUIDE_D.md) that Parin and Joka use: camelCase functions and variables, PascalCase types, `///` documentation comments and same-line braces.
Laravel names are kept where D allows it (`named`, `dailyAt`, `assertOk`).

## Contributing

See [TODO.md](TODO.md) for what is done, what is missing, how to test, and the rules the code follows.

## License

MIT. See [LICENSE](LICENSE). The vendored arsd files in `packages/server` are under the Boost Software License.
