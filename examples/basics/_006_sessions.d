/// This example shows how to use the session to count visits and to flash a message.
/// Sessions live in memory and are tied to a cookie.

import laravel;
import std.conv;

void routes(Router route) {
    route.get("/", (Request request) {
        auto session = sessionOf(request);
        auto visits = session.get("visits", "0").to!int + 1;
        session.put("visits", visits.to!string);
        // Flash data is only available during the next request.
        session.flash("status", "Thanks for coming back!");
        return Response.text("Visits: " ~ visits.to!string ~ "\nStatus: " ~ session.get("status", "none"));
    });

    route.get("/reset", (Request request) {
        sessionOf(request).forget("visits");
        return Response.redirect("/");
    });
}

mixin runDemo!routes;
