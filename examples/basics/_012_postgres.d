/// This example shows how to use PostgreSQL: migrations, the query builder and error codes.
/// It needs a server and the libpq client library (`apt install libpq5`, `dnf install libpq`).
/// Run `DATABASE_URL=postgres://user:password@127.0.0.1/laravel ./app migrate`, and then `./app`.
/// Try: `curl -X POST localhost:8000/api/users -H 'Content-Type: application/json' -d '{"name": "Ada", "email": "ada@example.com"}'`

import std.json;
import laravel;
import laravel.query;

Options options() {
    Options result;

    // The migrator talks to PostgreSQL through the driver. Each migration runs in a transaction.
    result.database = (Application app) => new PostgresDriver(app.env.get("DATABASE_URL"));
    result.migrations = [
        Migration("2026_01_01_000000_create_users_table", (Schema schema) {
            schema.create("users", (Blueprint table) {
                table.id();
                table.str("name");
                table.str("email").unique();
                table.timestamps();
            });
        }, (Schema schema) {
            // `down` is what `./app migrate:rollback` runs.
            schema.dropIfExists("users");
        }),
    ];

    result.api = (Router route, Application app) {
        // One connection, shared by all requests. Calls take turns, so it is safe but not a pool.
        auto db = new PostgresConnection(app.env.get("DATABASE_URL"));

        route.get("/users/{id}", (Request request) {
            try {
                // Values become parameters ($1, $2, ...), never SQL text, so they cannot change the query.
                auto found = db.table("users").select("id", "name", "email").where("id", request.param("id")).first();
                if (found.rows.length == 0) abort(404, "No such user.");
                return Response.json(props("id", found.first("id"), "name", found.first("name"), "email", found.first("email")));
            } catch (PostgresException e) {
                // 22P02 is "invalid text representation": the id was not a number.
                if (e.sqlState == "22P02") abort(404, "No such user.");
                throw e;
            }
        });

        route.get("/users", (Request request) {
            auto users = db.table("users").orderBy("id").limit(50).get();
            JSONValue[] list;
            foreach (i, row; users.rows) list ~= props("id", row[0], "name", row[1]);
            return Response.json(props("count", db.table("users").count(), "users", JSONValue(list)));
        });

        route.post("/users", (Request request) {
            auto data = request.validate(["name": "required|string|max:255", "email": "required|email"]);
            try {
                auto id = db.table("users").insertGetId(["name": data.get("name"), "email": data.get("email")]);
                return Response.json(props("id", id), 201);
            } catch (PostgresException e) {
                // 23505 is "unique violation": the email is taken.
                if (e.sqlState == "23505") abort(409, "That email is already registered.");
                throw e;
            }
        });
    };
    return result;
}

mixin runApp!options;
