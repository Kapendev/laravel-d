module app.routes.api;

import laravel;

/// Registered under the `/api` prefix.
void routes(Router route, Application app) {
    route.get("/version", (Request r) => Response.json(props("laravel", laravelVersion)));
}
