/// This example shows lazy Inertia props: optional, always and deferred props, and partial reloads.
/// A page sends its props to the browser as JSON. Lazy props are only computed when they are needed,
/// which keeps the first response small and fast. The tests at the bottom show what each kind does.

import std.json;
import inertia = laravel.inertia;
import laravel;

// Pretend this is a slow query.
JSONValue expensiveStats() {
    return props("users", 120, "posts", 3400);
}

Response index(Request request) {
    return inertia.render(request, "Users/Index", props("title", "People"), [
        // Left out until the page asks for it: `router.reload({ only: ['permissions'] })`.
        inertia.optional("permissions", () => JSONValue(["edit", "delete"])),
        // Left out of the first response. The page announces it, and the client loads it right after it appears.
        inertia.deferred("stats", () => expensiveStats()),
        // Sent on every response, even on partial reloads that did not ask for it.
        inertia.always("flash", () => JSONValue("Welcome back!")),
    ]);
}

Options options() {
    Options result;
    result.middleware = (MiddlewareStack stack, Application app) {
        stack.web ~= inertia.inertiaMiddleware(inertia.InertiaOptions());
    };
    result.web = (Router route, Application app) {
        route.get("/users", &index);
    };
    return result;
}

// What the browser sees. `visit` is a link click, and `reload` is a partial reload.
unittest {
    import laravel.testing;

    auto client = new TestClient(createTestApplication(options()));

    // The first visit: regular and always props, and the deferred prop is announced but not sent.
    client.visit("/users")
        .assertInertia("Users/Index").assertProp("title", "People").assertProp("flash", "Welcome back!")
        .assertMissingProp("permissions").assertMissingProp("stats").assertDeferred("stats");

    // The follow-up for the deferred prop: only `stats` is asked for. `title` is not sent, `flash` still is.
    client.reload("/users", "Users/Index", ["stats"])
        .assertProp("stats", props("users", 120, "posts", 3400)).assertProp("flash", "Welcome back!")
        .assertMissingProp("title").assertMissingProp("permissions");

    // An optional prop only appears when it is asked for by name.
    client.reload("/users", "Users/Index", ["permissions"]).assertProp("permissions", JSONValue(["edit", "delete"]));

    // `except` sends everything else.
    client.reload("/users", "Users/Index", null, ["title"]).assertMissingProp("title").assertProp("flash", "Welcome back!");
}

// Creates a main function that runs the application. Tests build without it, because they bring their own.
version (unittest) {} else mixin runApp!options;
