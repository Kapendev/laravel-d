// ---
// Copyright 2026 The laravel-d authors
// SPDX-License-Identifier: MIT
// ---

/// The Application: wiring of config, routing, middleware, events, scheduling and commands.
module laravel.foundation;

import std.conv;
import laravel.config;
import laravel.console;
import laravel.db;
import laravel.events;
import laravel.generators;
import laravel.http;
import laravel.inertia;
import laravel.routing;
import laravel.schedule;
import laravel.session;
import laravel.internal;
import laravel.support;
import laravel.validation;
import std.json;
import laravel.release;

/// Middleware groups. Entries run in order, after the framework's own.
final class MiddlewareStack {
    Middleware[] web;
    Middleware[] api;
    string[] csrfExcept = ["/api/*"];
}

/// Registry of broadcast channel authorizers (the broadcasting transport itself is not included).
final class Channels {
    bool delegate(Request)[string] authorizers;
    /// Registers a private channel authorizer.
    void privateChannel(string name, bool delegate(Request) authorize) { authorizers[name] = authorize; }
    /// Returns true if the request may join the channel.
    bool authorize(string name, Request r) {
        auto p = name in authorizers;
        return p !is null && (*p)(r);
    }
}

/// Fills the database with data. Run with `db:seed`.
struct Seeder {
    string name;
    void delegate(Application) run;
}

/// Everything an application declares. See `source/app/bootstrap/app.d` in a new project for a full example.
struct Options {
    /// Registers the web routes. These routes use sessions and CSRF protection.
    void delegate(Router, Application) web;
    /// Registers the API routes. These are mounted under `/api` and use no session.
    void delegate(Router, Application) api;
    /// Registers the broadcast channels.
    void delegate(Channels, Application) channels;
    /// The path of the health check. Use an empty string to disable it.
    string health = "/up";
    /// Adds middleware to the `web` and `api` groups.
    void delegate(MiddlewareStack, Application) middleware;
    /// The CORS settings of the API.
    CorsConfig cors;
    /// The console commands of the application.
    Command[] commands;
    /// Declares the scheduled tasks.
    void delegate(Schedule) schedule;
    /// Registers the event listeners.
    void delegate(EventDispatcher) listeners;
    /// The migrations, in the order they run.
    Migration[] migrations;
    /// The seeders, in the order they run.
    Seeder[] seeders;
    /// Creates the connection used by `migrate`. Leave it null to only allow `migrate --pretend`.
    Driver delegate(Application) database;
    /// The folder with `.env`, `public` and `resources`.
    string basePath = ".";
    /// Overrides for `.env` values, mainly used by tests.
    string[string] envOverrides;
}

/// Wires together the config, routing, middleware, events, scheduler and commands.
final class Application {
    Options options;
    Env env;
    Config config;
    Router router;
    Channels channels;
    EventDispatcher events;
    Schedule schedule;
    SessionStore sessions;
    string publicPath;
    private Command[string] commandMap;
    private Middleware[] globalMiddleware;

    this(Options options) {
        this.options = options;
        auto base = absolutePathOf(options.basePath);
        env = Env.load(base, options.envOverrides);
        config = Config.fromEnv(env, base);
        publicPath = base ~ "/public";
        router = new Router;
        channels = new Channels;
        events = new EventDispatcher;
        schedule = new Schedule;
        sessions = new SessionStore(config.sessionLifetimeMinutes);
        boot();
    }

    private void boot() {
        auto stack = new MiddlewareStack;
        if (options.middleware !is null) options.middleware(stack, this);

        auto webMw = [startSession(sessions, config.url.hasPrefix("https://")),
                      verifyCsrfToken(stack.csrfExcept)] ~ stack.web;

        if (options.health.length)
            router.get(options.health, (Request r) => Response.text("OK"));

        if (options.web !is null) {
            router.group("", webMw, (Router r) { options.web(r, this); });
            if (router.fallbackHandler !is null) {
                auto user = router.fallbackHandler;
                router.fallback((Request r) => runPipeline(webMw, r, user));
            }
        }
        if (options.api !is null)
            router.group("/api", stack.api, (Router r) { options.api(r, this); });
        if (options.channels !is null) options.channels(channels, this);
        if (options.listeners !is null) options.listeners(events);
        if (options.schedule !is null) options.schedule(schedule);

        globalMiddleware = [handleCors(options.cors)];

        foreach (c; builtinCommands() ~ options.commands) commandMap[c.name] = c;
    }

    // --- HTTP

    /// Handle one request. Never throws: errors become error responses.
    Response handle(Request req) {
        try
            return runPipeline(globalMiddleware, req, &dispatch);
        catch (Exception e)
            return errorResponse(req, e);
    }

    private Response dispatch(Request req) {
        if (auto file = staticFile(req)) return file;

        bool wrongMethod;
        auto route = router.resolve(req, wrongMethod);
        if (route is null) {
            if (wrongMethod) return errorResponse(req, new HttpException(405));
            if (router.fallbackHandler !is null) return safely(router.fallbackHandler, req);
            return errorResponse(req, new HttpException(404));
        }
        return runPipeline(route.middleware, req, (Request r) => safely(route.handler, r));
    }

    /// Run a handler, turning exceptions into responses so outer middleware still sees them.
    private Response safely(Handler h, Request req) {
        try return h(req);
        catch (Exception e) return errorResponse(req, e);
    }

    /// Converts an exception to a JSON, Inertia or HTML error response.
    Response errorResponse(Request req, Exception e) {
        if (auto invalid = cast(ValidationException) e) return validationResponse(req, invalid);
        auto http = cast(HttpException) e;
        int status = http !is null ? http.status : 500;
        string message = http !is null ? e.msg : "Server Error";
        if (http is null) {
            printError("[error] " ~ req.method ~ " " ~ req.path ~ ": " ~ e.msg ~ "\n");
            if (config.isDebug) message = e.msg;
        }
        if (req.wantsJson() && !req.isInertia)
            return Response.json(props("message", message), status);
        if (hasErrorPage()) {
            try return renderError(req, status, message);
            catch (Exception) {}
        }
        return Response.html("<!DOCTYPE html><title>" ~ status.to!string ~ "</title><p>" ~ status.to!string
            ~ " &mdash; " ~ escapeHtml(message) ~ "</p>", status);
    }

    /// JSON clients get Laravel's 422 body. Everyone else is sent back with the errors in the session,
    /// where `inertia.render` shows them as the `errors` prop.
    private Response validationResponse(Request req, ValidationException e) {
        auto errors = JSONValue(string[string].init);
        auto firstErrors = JSONValue(string[string].init);
        foreach (field, messages; e.errors) {
            JSONValue[] list;
            foreach (message; messages) list ~= JSONValue(message);
            errors[field] = JSONValue(list);
            firstErrors[field] = JSONValue(messages[0]);
        }
        if (req.wantsJson() && !req.isInertia) {
            return Response.json(props("message", e.msg, "errors", errors), 422);
        }
        auto session = sessionOf(req);
        if (session is null) return Response.text(e.msg, 422);
        session.flash("errors", firstErrors.toString);
        return Response.redirect(backPath(req));
    }

    /// Serve files from `public/`. Directory traversal and dotfiles are refused.
    private Response staticFile(Request req) {
        if (req.method != "GET" && req.method != "HEAD") return null;
        auto decoded = urlDecode(req.path, false);
        if (decoded == "/" || decoded.indexOf('\0') >= 0 || decoded.indexOf("..") >= 0) return null;
        if (decoded.indexOf('\\') >= 0 || decoded.indexOf(':') >= 0) return null;
        foreach (part; decoded.splitBy('/'))
            if (part.length && part[0] == '.') return null;
        if (decoded == "/hot") return null;
        // The checks above leave no `..`, no dot-files and no drive letters, so the path stays inside `public`.
        auto full = publicPath ~ decoded;
        if (!isRegularFile(full)) return null;
        auto res = new Response(readTextFile(full), 200, mimeType(extensionOf(full)));
        res.header("Cache-Control", decoded.hasPrefix("/build/") ? "public, max-age=31536000, immutable" : "public, max-age=3600");
        return res;
    }

    // --- Console

    /// Run a console command. `argv[0]` is the command name. Returns the exit code.
    int run(string[] argv, void delegate(string) output = null) {
        auto name = argv.length ? argv[0] : "list";
        auto p = name in commandMap;
        auto console = new Console(argv.length ? argv[1 .. $] : [], output);
        console.app = this;
        if (p is null) {
            console.error("Command \"" ~ name ~ "\" is not defined. Run `list` to see available commands.");
            return 1;
        }
        return p.run(console);
    }

    /// Returns all commands sorted by name.
    Command[] commands() {
        auto list = commandMap.values;
        // Insertion sort by name. There are few commands.
        foreach (i; 1 .. list.length) {
            auto item = list[i];
            auto j = i;
            while (j > 0 && list[j - 1].name > item.name) {
                list[j] = list[j - 1];
                j -= 1;
            }
            list[j] = item;
        }
        return list;
    }

    private Command[] builtinCommands() {
        return [
            cast(Command) new ListCommand, new AboutCommand, new ServeCommand, new RouteListCommand, new KeyGenerateCommand,
            new MigrateCommand, new MigrateStatusCommand, new MigrateRollbackCommand, new MigrateResetCommand, new DbSeedCommand,
            new ScheduleListCommand, new ScheduleRunCommand,
            new MakeHandlerCommand, new MakeCommandCommand, new MakeEventCommand,
        ];
    }
}

/// The path to send the visitor back to: the path of the `Referer`, or `/`.
/// Only the path is used, never the host, so a forged `Referer` cannot redirect to another site.
private string backPath(Request req) {
    auto referer = req.header("referer");
    auto scheme = referer.indexOf("://");
    if (scheme < 0) return "/";
    auto rest = referer[scheme + 3 .. $];
    auto slash = rest.indexOf('/');
    if (slash < 0) return "/";
    auto path = rest[slash .. $];
    if (path.hasPrefix("//") || path.indexOf('\\') >= 0 || path.indexOf('\r') >= 0 || path.indexOf('\n') >= 0) return "/";
    return path;
}

private string mimeType(string ext) {
    switch (ext) {
    case ".html": return "text/html; charset=utf-8";
    case ".css": return "text/css; charset=utf-8";
    case ".js": case ".mjs": return "text/javascript; charset=utf-8";
    case ".json": case ".map": return "application/json";
    case ".svg": return "image/svg+xml";
    case ".png": return "image/png";
    case ".jpg": case ".jpeg": return "image/jpeg";
    case ".gif": return "image/gif";
    case ".webp": return "image/webp";
    case ".ico": return "image/x-icon";
    case ".woff": return "font/woff";
    case ".woff2": return "font/woff2";
    case ".txt": return "text/plain; charset=utf-8";
    default: return "application/octet-stream";
    }
}

// --- Built-In Commands

private Application appOf(Console c) { return cast(Application) c.app; }

private final class ListCommand : Command {
    override string name() { return "list"; }
    override string description() { return "List the available commands"; }
    override int run(Console c) {
        c.line("laravel-d " ~ laravelVersion);
        c.line();
        string[][] rows;
        foreach (cmd; appOf(c).commands) rows ~= [cmd.name, cmd.description];
        c.table(["Command", "Description"], rows);
        return 0;
    }
}

private final class RouteListCommand : Command {
    override string name() { return "route:list"; }
    override string description() { return "List all registered routes"; }
    override int run(Console c) {
        string[][] rows;
        foreach (r; appOf(c).router.routes) rows ~= [r.method, r.pattern, r.routeName];
        c.table(["Method", "URI", "Name"], rows);
        return 0;
    }
}

private final class KeyGenerateCommand : Command {
    override string name() { return "key:generate"; }
    override string description() { return "Set the application key in .env"; }
    override int run(Console c) {
        import std.base64;
        auto app = appOf(c);
        auto path = app.config.basePath ~ "/.env";
        string key = "base64:" ~ Base64.encode(randomBytes(32)).idup;
        string[] lines;
        bool replaced;
        if (fileExists(path))
            foreach (l; readTextFile(path).splitLines) {
                if (l.hasPrefix("APP_KEY=")) { lines ~= "APP_KEY=" ~ key; replaced = true; } else lines ~= l.idup;
            }
        if (!replaced) lines ~= "APP_KEY=" ~ key;
        writeFile(path, lines.joinBy("\n") ~ "\n");
        c.info("Application key set. It is reserved for signing and encryption features, which do not exist yet.");
        return 0;
    }
}

private final class MigrateCommand : Command {
    override string name() { return "migrate"; }
    override string description() { return "Run pending migrations (--pretend prints the SQL)"; }
    override int run(Console c) {
        auto app = appOf(c);
        Driver driver;
        PretendDriver pretend;
        if (c.hasOption("pretend") || app.options.database is null) {
            if (!c.hasOption("pretend")) {
                c.error("No database driver is configured (Options.database). Use --pretend to print the SQL.");
                return 1;
            }
            pretend = new PretendDriver;
            driver = pretend;
        }

        try {
            if (driver is null) driver = app.options.database(app);
            auto migrator = new Migrator(driver, app.options.migrations);
            migrator.onRan = (string name) { c.info("Migrated: " ~ name); };
            auto ran = migrator.run();
            if (ran.length == 0) c.info("Nothing to migrate.");
            if (pretend !is null) foreach (s; pretend.statements) c.line(s ~ ";");
        } catch (Exception e) {
            // A failed migration was undone. The ones above it were saved.
            c.error(e.msg);
            return 1;
        }
        return 0;
    }
}

private final class MigrateRollbackCommand : Command {
    override string name() { return "migrate:rollback"; }
    override string description() { return "Undo the last batch of migrations (--step=N for more batches)"; }
    override int run(Console c) {
        int batches = 1;
        try {
            batches = c.option("step", "1").to!int;
        } catch (Exception) {
            c.error("--step needs a number.");
            return 1;
        }
        return undoMigrations(c, batches);
    }
}

private final class MigrateResetCommand : Command {
    override string name() { return "migrate:reset"; }
    override string description() { return "Undo every migration"; }
    override int run(Console c) { return undoMigrations(c, int.max); }
}

/// Rolls back batches of migrations for the two commands above.
private int undoMigrations(Console c, int batches) {
    auto app = appOf(c);
    if (app.options.database is null) {
        c.error("No database driver is configured (Options.database).");
        return 1;
    }
    try {
        auto migrator = new Migrator(app.options.database(app), app.options.migrations);
        migrator.onRolledBack = (string name) { c.info("Rolled back: " ~ name); };
        if (migrator.rollback(batches).length == 0) c.info("Nothing to roll back.");
    } catch (Exception e) {
        c.error(e.msg);
        return 1;
    }
    return 0;
}

private final class DbSeedCommand : Command {
    override string name() { return "db:seed"; }
    override string description() { return "Run the seeders (--class=name for one)"; }
    override int run(Console c) {
        auto app = appOf(c);
        auto only = c.option("class");
        auto count = 0;
        try {
            foreach (seeder; app.options.seeders) {
                if (only.length && seeder.name != only) continue;
                seeder.run(app);
                c.info("Seeded: " ~ seeder.name);
                count += 1;
            }
        } catch (Exception e) {
            c.error(e.msg);
            return 1;
        }
        if (count == 0) {
            c.error(only.length ? "There is no seeder named " ~ only ~ "." : "There are no seeders.");
            return 1;
        }
        return 0;
    }
}

private final class MigrateStatusCommand : Command {
    override string name() { return "migrate:status"; }
    override string description() { return "List migrations and whether they have run"; }
    override int run(Console c) {
        auto app = appOf(c);
        if (app.options.database is null) { c.error("No database driver is configured."); return 1; }
        string[] pending;
        try {
            pending = new Migrator(app.options.database(app), app.options.migrations).pending();
        } catch (Exception e) {
            c.error(e.msg);
            return 1;
        }
                string[][] rows;
        foreach (m; app.options.migrations) rows ~= [m.name, pending.contains(m.name) ? "Pending" : "Ran"];
        c.table(["Migration", "Status"], rows);
        return 0;
    }
}

private final class ScheduleListCommand : Command {
    override string name() { return "schedule:list"; }
    override string description() { return "List the scheduled tasks"; }
    override int run(Console c) {
        string[][] rows;
        foreach (t; appOf(c).schedule.tasks) rows ~= [t.expression, t.command];
        c.table(["Cron", "Command"], rows);
        return 0;
    }
}

private final class ScheduleRunCommand : Command {
    override string name() { return "schedule:run"; }
    override string description() { return "Run the scheduled tasks that are due (call every minute from cron)"; }
    override int run(Console c) {
        auto app = appOf(c);
        auto now = localClockTime();
        int ran, failed;
        foreach (t; app.schedule.tasks) {
            if (!t.isDue(now.hour, now.minute)) continue;
            ran++;
            if (app.run(t.command.splitBy(' '), null) != 0) failed++;
        }
        if (ran == 0) c.info("No scheduled commands are ready to run.");
        return failed ? 1 : 0;
    }
}

private final class AboutCommand : Command {
    override string name() { return "about"; }
    override string description() { return "Display basic information about the application"; }
    override int run(Console c) {
        auto app = appOf(c);
        c.line("laravel-d " ~ laravelVersion);
        c.line();
        c.table(["Key", "Value"], [
            ["Application", app.config.name],
            ["Environment", app.config.environment],
            ["Debug", app.config.isDebug ? "enabled" : "disabled"],
            ["URL", app.config.url],
            ["Base path", app.config.basePath],
            ["Compiler", __VENDOR__ ~ " (D " ~ (__VERSION__ / 1000).to!string ~ "." ~ (__VERSION__ % 1000).to!string ~ ")"],
            ["Routes", app.router.routes.length.to!string],
            ["Commands", app.commands.length.to!string],
            ["Scheduled tasks", app.schedule.tasks.length.to!string],
            ["Migrations", app.options.migrations.length.to!string],
        ]);
        return 0;
    }
}

// --- Generators

/// Runs a generator for the first argument of the command.
private int generate(Console c, GeneratedFile function(string) make, string kind) {
    if (c.arguments.length == 0) {
        c.error("Missing name. Example: make:" ~ kind ~ " Posts");
        return 1;
    }
    auto name = c.arguments[0];
    if (!isValidName(name)) {
        c.error("The name can only have letters, digits and underscores.");
        return 1;
    }
    auto file = make(name);
    if (!writeGenerated(appOf(c).config.basePath, file, c.hasOption("force"))) {
        c.error(file.path ~ " already exists. Use --force to overwrite it.");
        return 1;
    }
    c.info("Created: " ~ file.path);
    c.line();
    c.line(file.hint);
    return 0;
}

private final class MakeHandlerCommand : Command {
    override string name() { return "make:handler"; }
    override string description() { return "Create a request handler module"; }
    override int run(Console c) { return generate(c, &makeHandler, "handler"); }
}

private final class MakeCommandCommand : Command {
    override string name() { return "make:command"; }
    override string description() { return "Create a console command"; }
    override int run(Console c) { return generate(c, &makeCommand, "command"); }
}

private final class MakeEventCommand : Command {
    override string name() { return "make:event"; }
    override string description() { return "Create an event class"; }
    override int run(Console c) { return generate(c, &makeEvent, "event"); }
}

private final class ServeCommand : Command {
    override string name() { return "serve"; }
    override string description() { return "Start the HTTP server (--host=, --port=, --workers=)"; }
    override int run(Console c) {
        import laravel.server;
        auto app = appOf(c);
        try {
            serve(app, c.option("host", "127.0.0.1"), c.option("port", "8000").to!ushort,
                  c.option("workers", "8").to!size_t);
        } catch (Exception e) { c.error(e.msg); return 1; }
        return 0;
    }
}

// --- Entry Points

/// Creates a main function that runs the application described by the given options function.
/// Without arguments, the HTTP server starts. Otherwise the first argument is the command to run.
mixin template runApp(alias optionsFunc) {
    int main(string[] args) {
        return new Application(optionsFunc()).run(args.length > 1 ? args[1 .. $] : ["serve"]);
    }
}

/// Creates a main function that serves the routes registered by the given function.
/// CSRF checks are disabled, so this is meant for demos and experiments.
mixin template runDemo(alias routesFunc) {
    int main(string[] args) {
        Options options;
        options.web = (Router route, Application app) { routesFunc(route); };
        options.middleware = (MiddlewareStack stack, Application app) { stack.csrfExcept = ["*"]; };
        return new Application(options).run(args.length > 1 ? args[1 .. $] : ["serve"]);
    }
}

// --- Tests

private Response send(Application app, string method, string path, string[string] headers = null, string content = "") {
    auto request = new Request;
    request.method = method;
    request.path = path;
    request.content = content;
    foreach (k, v; headers) request.headers[k] = v;
    request.cookies = parseCookies(request.header("cookie"));
    return app.handle(request);
}

private Application testApplication() {
    Options options;
    options.envOverrides = ["APP_ENV": "testing"];
    options.basePath = "/nonexistent";
    options.web = (Router route, Application app) {
        route.get("/", (Request request) => Response.text("home"));
        route.post("/save", (Request request) => Response.text("saved"));
        route.get("/boom", delegate Response(Request request) { throw new Exception("secret detail"); });
    };
    options.api = (Router route, Application app) {
        route.post("/save", (Request request) => Response.json(props("saved", true)));
    };
    return new Application(options);
}

// Errors are JSON for the API and HTML for the web, and never leak details outside debug mode.
unittest {
    auto app = testApplication();
    assert(send(app, "GET", "/nope").status == 404);
    auto api = send(app, "GET", "/api/nope");
    assert(api.status == 404 && api.headerValue("Content-Type") == "application/json");
    assert(send(app, "POST", "/").status == 405);
    auto boom = send(app, "GET", "/boom");
    assert(boom.status == 500 && boom.content.indexOf("secret detail") < 0);
}

// Web writes need the CSRF token, API writes do not.
unittest {
    auto app = testApplication();
    assert(send(app, "POST", "/save").status == 419);
    assert(send(app, "POST", "/api/save").status == 200);

    auto first = send(app, "GET", "/");
    string cookies;
    string token;
    foreach (c; first.setCookies) {
        auto pair = c.splitBy(';')[0];
        cookies ~= (cookies.length ? "; " : "") ~ pair;
        if (pair.hasPrefix("XSRF-TOKEN=")) token = pair["XSRF-TOKEN=".length .. $];
    }
    assert(token.length > 0);
    auto ok = send(app, "POST", "/save", ["cookie": cookies, "x-xsrf-token": token]);
    assert(ok.status == 200);
    assert(send(app, "POST", "/save", ["cookie": cookies, "x-xsrf-token": "wrong"]).status == 419);
}

// Response headers are case-insensitive.
unittest {
    auto response = Response.text("x").header("content-type", "text/csv");
    assert(response.headers.length == 1 && response.headerValue("Content-Type") == "text/csv");
}

// Files outside `public` can never be reached.
unittest {
    auto app = testApplication();
    foreach (path; ["/../.env", "/%2e%2e/.env", "/.env", "/a\\..\\b", "/C:/Windows/win.ini"]) {
        assert(send(app, "GET", path).status == 404, path);
    }
}

// Failed validation answers JSON clients with 422, and sends everyone else back with the errors.
unittest {
    Options options;
    options.envOverrides = ["APP_ENV": "testing"];
    options.basePath = "/nonexistent";
    options.web = (Router route, Application app) {
        route.post("/signup", (Request request) {
            auto data = request.validate(["email": "required|email", "age": "nullable|integer|min:18"]);
            return Response.text("welcome " ~ data.get("email"));
        });
        route.get("/form", (Request request) => Response.text(sessionOf(request).get("errors", "none")));
    };
    options.api = (Router route, Application app) {
        route.post("/signup", (Request request) {
            auto data = request.validate(["email": "required|email"]);
            return Response.json(props("email", data.get("email")), 201);
        });
    };
    auto app = new Application(options);

    // JSON clients.
    auto json = send(app, "POST", "/api/signup", ["content-type": "application/json"], `{"email": "nope"}`);
    assert(json.status == 422 && json.headerValue("Content-Type") == "application/json");
    assert(json.content.indexOf(`"errors":{"email":["The email field must be a valid email address."]}`) >= 0);
    assert(json.content.indexOf(`"message":"The email field must be a valid email address."`) >= 0);
    assert(send(app, "POST", "/api/signup", ["content-type": "application/json"], `{"email": "a@b.co"}`).status == 201);

    // Web forms: redirect back with the errors flashed.
    auto page = send(app, "GET", "/form");
    string cookies;
    string token;
    foreach (c; page.setCookies) {
        auto pair = c.splitBy(';')[0];
        cookies ~= (cookies.length ? "; " : "") ~ pair;
        if (pair.hasPrefix("XSRF-TOKEN=")) token = pair["XSRF-TOKEN=".length .. $];
    }
    auto headers = ["cookie": cookies, "x-xsrf-token": token, "referer": "http://localhost:8000/form?x=1",
                    "content-type": "application/x-www-form-urlencoded"];
    auto back = send(app, "POST", "/signup", headers, "email=bad&age=3");
    assert(back.status == 302 && back.headerValue("Location") == "/form?x=1");
    auto again = send(app, "GET", "/form", ["cookie": cookies]);
    assert(again.content.indexOf("The email field must be a valid email address.") >= 0);
    assert(again.content.indexOf("age") >= 0);
    // The errors are gone on the next request.
    assert(send(app, "GET", "/form", ["cookie": cookies]).content == "none");
    // A forged Referer cannot send the visitor to another site.
    headers["referer"] = "https://evil.example//attacker.test";
    assert(send(app, "POST", "/signup", headers, "email=bad").headerValue("Location") == "/");
    // Valid input goes through.
    assert(send(app, "POST", "/signup", headers, "email=ada%40example.com").content == "welcome ada@example.com");
}
