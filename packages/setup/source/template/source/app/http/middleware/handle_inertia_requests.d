module app.http.middleware.handle_inertia_requests;

import std.json;
import laravel;
import inertia = laravel.inertia;

/// Shares props with every Inertia page and configures the error page.
Middleware handleInertiaRequests(Application app) {
    inertia.InertiaOptions o;
    o.basePath = app.config.basePath;
    o.errorPage = "Error";
    o.share = (Request request) {
        auto session = sessionOf(request);
        auto hasStatus = session !is null && session.has("status");
        return props(
            "name", app.config.name,
            "status", hasStatus ? JSONValue(session.get("status")) : JSONValue(null),
        );
    };
    return inertia.inertiaMiddleware(o);
}
