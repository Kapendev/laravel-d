# Tour: build a bookmarks API

This tour builds one small program from nothing: a bookmarks API with PostgreSQL, validation, a token for writes, a command and some tests.
Every step adds a few lines. The finished program is [examples/tour/bookmarks.d](examples/tour/bookmarks.d). It was run against a real PostgreSQL server, and its tests run with the other examples.

You need a D compiler, and for the database part PostgreSQL plus the libpq client library (`apt install libpq5`, `dnf install libpq`).

A new project from `dub init -t laravel-d` spreads the same code over `source/app/...`. Here it all lives in one file, so you can see every piece at once.

## 1. Say hello

```d
import laravel;

void routes(Router route) {
    route.get("/", (Request request) => Response.text("Hello!"));
}

mixin runDemo!routes;
```

Run it with `./scripts/run hello.d` (or `dub run`) and open `http://127.0.0.1:8000`.
`runDemo` is the shortcut for demos: it builds the application, turns off CSRF checks and starts the server. A real program uses `runApp`, which we meet in step 2.

A handler is any function that takes a `Request` and returns a `Response`. Lambdas, functions (`&show`) and delegates all work.

## 2. Describe the application

`runApp` wants a function that returns `Options`, one place that lists everything the application is made of:

```d
Options options() {
    Options result;
    result.api = (Router route, Application app) {
        route.get("/bookmarks", (Request request) => Response.json(props("count", 0)));
    };
    return result;
}

mixin runApp!options;
```

Routes in `result.api` live under `/api`, answer errors as JSON and need no session or CSRF token. Routes in `result.web` are for browsers: they get sessions and CSRF protection.
`props("a", 1, "b", "x")` builds a JSON object from pairs.

The compiled program is also your command line. Try `./app list`, `./app route:list` and `./app about`.

## 3. A table

Describe the table as a migration. The second function is what `migrate:rollback` runs:

```d
Migration[] migrations() {
    return [
        Migration("2026_01_01_000000_create_bookmarks_table", (Schema schema) {
            schema.create("bookmarks", (Blueprint table) {
                table.id();
                table.str("title");
                table.str("url");
                table.str("tag").nullable().index();
                table.timestamps();
            });
        }, (Schema schema) {
            schema.dropIfExists("bookmarks");
        }),
    ];
}
```

Tell the application where the database is and which migrations it has:

```d
result.database = (Application app) => new PostgresDriver(app.env.get("DATABASE_URL"));
result.migrations = migrations();
```

```sh
export DATABASE_URL=postgres://user:password@127.0.0.1/laravel
./app migrate              # Runs the pending migrations, each one in a transaction.
./app migrate:status
./app migrate:rollback     # Undoes the last batch. Run migrate again to bring it back.
```

`./app migrate --pretend` prints the SQL instead of running it, which is also a good way to see what the schema builder makes.
Names like `DATABASE_URL` and `API_TOKEN` come from the environment, or from a `.env` file in the folder you run the program from.

## 4. Create a bookmark

```d
Response store(Request request, Database db) {
    auto input = request.validate([
        "title": "required|string|max:255",
        "url": "required|url|max:2000",
        "tag": "nullable|alpha_dash|max:30",
    ]);
    auto now = Clock.currTime.toISOExtString;
    auto id = db.get.table("bookmarks").insertGetId([
        "title": input.get("title"),
        "url": input.get("url"),
        "tag": input.has("tag") ? input.get("tag") : null,
        "created_at": now,
        "updated_at": now,
    ]);
    return Response.json(props("id", id), 201);
}
```

Two things happen here that are worth knowing.

**Validation.** Rules are Laravel's rule strings. If one fails, `validate` throws, and you do not need to catch it: JSON clients get a `422` with `{"message": ..., "errors": {"title": ["The title field is required."]}}`.
Browsers are sent back to the page they came from, with the errors flashed into the session. The result, `input`, only has the fields that had rules.

**The query builder.** `db.get.table("bookmarks")` starts a query. Values never become part of the SQL text: they travel as parameters (`$1`, `$2`, ...), and table names, column names and operators are checked and quoted.
Try to break it and you get an exception, not an injection. The SQL for the insert above is `insert into "bookmarks" ("created_at", "tag", "title", "updated_at", "url") values ($1, $2, $3, $4, $5) returning *`.

`Database` in the code is a few lines that make the connection on first use, so the program starts (and the tests run) without a database:

```d
final class Database {
    private string _url;
    private PostgresConnection _connection;

    this(string url) { _url = url; }

    PostgresConnection get() {
        synchronized (this) {
            if (_connection is null) _connection = new PostgresConnection(_url);
            return _connection;
        }
    }
}
```

One connection is shared by all request threads. Calls take turns, so it is safe, but it is not a pool.

## 5. Read, filter, search

```d
Response index(Request request, Database db) {
    auto input = request.validate([
        "tag": "nullable|alpha_dash|max:30",
        "q": "nullable|string|max:100",
        "per_page": "nullable|integer|between:1,100",
    ]);
    auto query = db.get.table("bookmarks").select("id", "title", "url", "tag")
        .orderBy("id", true).limit(input.getInt("per_page", 20));
    if (input.has("tag")) query.where("tag", input.get("tag"));
    if (input.has("q")) query.where("title", "ilike", "%" ~ likeEscape(input.get("q")) ~ "%");
    // ...turn query.get() into JSON
}
```

Validation works on query strings too, so `?per_page=500` is a `422`, not a surprise.
`likeEscape` is ten lines in the example. It matters: without it a search for `%` would match every row, because `%` and `_` are wildcards inside a `like`.
A builder cannot know whether you meant the wildcard, so it leaves that to you.

`first()`, `value("column")`, `count()` and `exists()` are the other ways to read. Show one bookmark like this, and note the `try`:

```d
try {
    auto found = db.get.table("bookmarks").where("id", request.param("id")).first();
    if (found.rows.length == 0) abort(404, "No such bookmark.");
    // ...
} catch (PostgresException e) {
    if (e.sqlState == "22P02") abort(404, "No such bookmark.");   // The id was not a number.
    throw e;
}
```

Every value from the database is text, because PostgreSQL's wire format is text and the framework does not guess types.
`result.isNull(row, column)` tells NULL from an empty string, and `PostgresException.sqlState` is the five-letter code PostgreSQL sends. `23505` (a duplicate key) is the one you will meet most.

## 6. Guard the writes

Middleware is a function that gets the request and a way to continue:

```d
Middleware requireToken(Application app) {
    return (Request request, Next next) {
        auto expected = app.env.get("API_TOKEN");
        auto sent = request.header("authorization");
        if (expected.length == 0 || !sent.startsWith("Bearer ") || !constantTimeEquals(sent["Bearer ".length .. $], expected)) {
            abort(401, "A valid token is needed.");
        }
        return next(request);
    };
}
```

It fails closed: with no `API_TOKEN` set, nobody can write. `constantTimeEquals` compares without leaking, through timing, how much of the token was right.
Attach it to a group so the reads stay open:

```d
route.group("", [requireToken(app)], (Router secured) {
    secured.post("/bookmarks", (Request request) => store(request, db));
    secured.del("/bookmarks/{id}", (Request request) => destroy(request, db));
});
```

```sh
curl -X POST localhost:8000/api/bookmarks -H 'Authorization: Bearer secret' -H 'Content-Type: application/json' \
     -d '{"title": "The D Language", "url": "https://dlang.org", "tag": "lang"}'
```

## 7. A command and a schedule

```d
final class Stats : Command {
    override string name() { return "bookmarks:stats"; }
    override string description() { return "Show how many bookmarks there are"; }
    override int run(Console console) {
        auto app = cast(Application) console.app;      // A command can reach the application.
        auto db = new Database(app.env.get("DATABASE_URL"));
        console.line("Bookmarks: " ~ db.get.table("bookmarks").count().to!string);
        return 0;
    }
}
```

```d
result.commands = [new Stats];
result.schedule = (Schedule schedule) {
    schedule.command("bookmarks:stats").dailyAt("08:00");
};
```

`./app bookmarks:stats` runs it. `./app schedule:list` shows when tasks run, and one cron line, `* * * * * cd /path/to/app && ./app schedule:run`, makes the schedule happen.
Generators write the boilerplate for you: `./app make:command SendReport`, `make:handler`, `make:event`.

## 8. Test it without a database

The test client sends requests straight into the application, with cookies and the CSRF token handled like a browser would, so nothing listens on a port:

```d
unittest {
    import laravel.testing;

    auto client = new TestClient(createTestApplication(options(), ["API_TOKEN": "secret"]));
    client.postJson("/api/bookmarks", props("title", "D", "url", "https://dlang.org")).assertStatus(401);

    auto authorized = client.withHeader("authorization", "Bearer secret");
    authorized.postJson("/api/bookmarks", props("title", "", "url", "not a url")).assertStatus(422);
}
```

These tests stop at the token and at validation, before any query runs, which is why the lazy `Database` is there.
For code that does touch the database, point `DATABASE_URL` at a scratch database and use `PostgresConnection` directly. The framework's own database tests run when `LARAVEL_D_TEST_DATABASE_URL` is set.

Run the example's tests with `./scripts/laravel_helpers/build_all_examples`, which builds every example and runs the ones that have tests.

## Where next

- **A frontend.** `dub init -t laravel-d` gives you Inertia, React and Tailwind. A handler calls `inertia.render(request, "Bookmarks/Index", props(...))`, and validation errors arrive as the page's `errors` prop. Expensive data can be an `optional` or `deferred` prop, which is only computed when the page asks for it ([example](examples/basics/_013_inertia.d)).
- **Browsers instead of JSON.** Put routes in `result.web`. Forms need the CSRF token, which the framework puts in the `XSRF-TOKEN` cookie, and sessions give you `sessionOf(request).flash("status", "Saved")`.
- **Seeding.** `Options.seeders` and `./app db:seed` fill tables with starting data. See `source/database/seeders/all.d` in a new project.
- **The other examples** in [examples](examples/) each show one idea in a single file.
- **The cheatsheet**, [CHEATSHEET.md](CHEATSHEET.md), lists what to write for each thing you would do in Laravel.
