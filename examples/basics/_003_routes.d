/// This example shows how to use route parameters, groups, named routes and fallback routes.

import laravel;

void routes(Router route) {
    route.get("/", (Request request) => Response.html(`<a href="/users/42">User 42</a>`));

    // Route parameters are written inside braces.
    route.get("/users/{id}", (Request request) {
        return Response.text("User " ~ request.param("id"));
    }).named("users.show");

    // Groups share a prefix. This one creates `/admin/stats`.
    route.group("/admin", [], (Router admin) {
        admin.get("/stats", (Request request) => Response.text("Stats"));
    });

    // Redirects are plain responses.
    route.get("/me", (Request request) => Response.redirect("/users/42"));

    // The fallback runs when no route matches.
    route.fallback(delegate Response(Request request) {
        throw new HttpException(404, "There is nothing here.");
    });
}

mixin runDemo!routes;
