/// The finished program of the TOUR.md walkthrough: a small bookmarks API on PostgreSQL.
///
/// DATABASE_URL=postgres://user:password@127.0.0.1/laravel API_TOKEN=secret ./app migrate
/// DATABASE_URL=postgres://user:password@127.0.0.1/laravel API_TOKEN=secret ./app

import std.algorithm;
import std.conv;
import std.datetime;
import std.json;
import laravel;
import laravel.query;

// --- The database

/// The connection is made when the first request needs it, so the app starts (and the tests run) without a database.
final class Database {
    private string _url;
    private PostgresConnection _connection;

    this(string url) {
        _url = url;
    }

    PostgresConnection get() {
        synchronized (this) {
            if (_connection is null) _connection = new PostgresConnection(_url);
            return _connection;
        }
    }
}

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

// --- Middleware

/// Writes need `Authorization: Bearer <API_TOKEN>`. Without an API_TOKEN nobody can write.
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

// --- Handlers

/// Makes text safe to use inside a LIKE pattern: `%` and `_` would match anything.
string likeEscape(string text) {
    string result;
    foreach (c; text) {
        if (c == '\\' || c == '%' || c == '_') result ~= '\\';
        result ~= c;
    }
    return result;
}

JSONValue bookmarkJson(PostgresResult found, size_t row) {
    return props("id", found.rows[row][0], "title", found.rows[row][1], "url", found.rows[row][2],
        "tag", found.isNull(row, 3) ? JSONValue(null) : JSONValue(found.rows[row][3]));
}

Response index(Request request, Database db) {
    auto input = request.validate(["tag": "nullable|alpha_dash|max:30", "q": "nullable|string|max:100", "per_page": "nullable|integer|between:1,100"]);
    auto query = db.get.table("bookmarks").select("id", "title", "url", "tag").orderBy("id", true).limit(input.getInt("per_page", 20));
    if (input.has("tag")) query.where("tag", input.get("tag"));
    if (input.has("q")) query.where("title", "ilike", "%" ~ likeEscape(input.get("q")) ~ "%");

    auto found = query.get();
    JSONValue[] list;
    foreach (row; 0 .. found.rows.length) list ~= bookmarkJson(found, row);
    return Response.json(props("bookmarks", JSONValue(list)));
}

Response show(Request request, Database db) {
    try {
        auto found = db.get.table("bookmarks").select("id", "title", "url", "tag").where("id", request.param("id")).first();
        if (found.rows.length == 0) abort(404, "No such bookmark.");
        return Response.json(bookmarkJson(found, 0));
    } catch (PostgresException e) {
        if (e.sqlState == "22P02") abort(404, "No such bookmark.");   // The id was not a number.
        throw e;
    }
}

Response store(Request request, Database db) {
    auto input = request.validate(["title": "required|string|max:255", "url": "required|url|max:2000", "tag": "nullable|alpha_dash|max:30"]);
    auto now = Clock.currTime.toISOExtString;
    auto id = db.get.table("bookmarks").insertGetId(["title": input.get("title"), "url": input.get("url"),
        "tag": input.has("tag") ? input.get("tag") : null, "created_at": now, "updated_at": now]);
    return Response.json(props("id", id), 201);
}

Response destroy(Request request, Database db) {
    try {
        if (db.get.table("bookmarks").where("id", request.param("id")).del() == 0) abort(404, "No such bookmark.");
        return Response.noContent();
    } catch (PostgresException e) {
        if (e.sqlState == "22P02") abort(404, "No such bookmark.");
        throw e;
    }
}

// --- The command

/// `./app bookmarks:stats` shows how many bookmarks there are. It also runs every morning (see `schedule` below).
final class Stats : Command {
    override string name() { return "bookmarks:stats"; }
    override string description() { return "Show how many bookmarks there are"; }
    override int run(Console console) {
        // A command can reach the application through the console.
        auto app = cast(Application) console.app;
        auto db = new Database(app.env.get("DATABASE_URL"));
        console.line("Bookmarks: " ~ db.get.table("bookmarks").count().to!string);
        return 0;
    }
}

// --- The application

Options options() {
    Options result;
    result.database = (Application app) => new PostgresDriver(app.env.get("DATABASE_URL"));
    result.migrations = migrations();
    result.commands = [new Stats];
    result.schedule = (Schedule schedule) {
        schedule.command("bookmarks:stats").dailyAt("08:00");
    };

    result.api = (Router route, Application app) {
        auto db = new Database(app.env.get("DATABASE_URL"));

        route.get("/bookmarks", (Request request) => index(request, db));
        route.get("/bookmarks/{id}", (Request request) => show(request, db)).named("bookmarks.show");

        // Everything inside this group needs the token.
        route.group("", [requireToken(app)], (Router secured) {
            secured.post("/bookmarks", (Request request) => store(request, db));
            secured.del("/bookmarks/{id}", (Request request) => destroy(request, db));
        });
    };
    return result;
}

// The tests do not need a database: they stop at the token and at validation, before any query runs.
unittest {
    import laravel.testing;

    auto client = new TestClient(createTestApplication(options(), ["API_TOKEN": "secret"]));

    client.postJson("/api/bookmarks", props("title", "D", "url", "https://dlang.org")).assertStatus(401);
    client.withHeader("authorization", "Bearer wrong").postJson("/api/bookmarks", props("title", "D", "url", "https://dlang.org")).assertStatus(401);

    auto authorized = new TestClient(createTestApplication(options(), ["API_TOKEN": "secret"])).withHeader("authorization", "Bearer secret");
    auto failed = authorized.postJson("/api/bookmarks", props("title", "", "url", "not a url", "tag", "bad tag!"));
    failed.assertStatus(422);
    auto errors = failed.json["errors"];
    assert("title" in errors.object && "url" in errors.object && "tag" in errors.object);

    // No token configured: nobody can write, not even with an empty one.
    new TestClient(createTestApplication(options())).withHeader("authorization", "Bearer ").postJson("/api/bookmarks", props("title", "D", "url", "https://dlang.org")).assertStatus(401);
    assert(likeEscape("50%_off\\") == "50\\%\\_off\\\\");
}

// Creates a main function that runs the application. Tests build without it, because they bring their own.
version (unittest) {} else mixin runApp!options;
