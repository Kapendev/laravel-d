module app.routes.web;

import laravel;
import welcome = app.handlers.welcome;

void routes(Router route, Application app) {
    route.get("/", &welcome.show).named("home");

    route.fallback(delegate Response(Request r) { throw new HttpException(404); });
}
