/// This example shows how to write middleware and how to attach it to the web and API groups.

import laravel;
import std.datetime.stopwatch;
import std.conv;

// A middleware gets the request and a function that runs the rest of the pipeline.
Response timing(Request request, Next next) {
    auto watch = StopWatch(AutoStart.yes);
    auto response = next(request);
    return response.header("X-Time-Us", watch.peek.total!"usecs".to!string);
}

Response onlyAdmins(Request request, Next next) {
    if (request.header("x-admin") != "yes") abort(403, "Admins only.");
    return next(request);
}

Options options() {
    Options result;
    result.middleware = (MiddlewareStack stack, Application app) {
        stack.web ~= toMiddleware(&timing);
        stack.api ~= toMiddleware(&timing);
    };
    result.web = (Router route, Application app) {
        route.get("/", (Request request) => Response.text("Look at the X-Time-Us header."));
        // Middleware can also be attached to a group of routes.
        route.group("/admin", [toMiddleware(&onlyAdmins)], (Router admin) {
            admin.get("/", (Request request) => Response.text("Welcome, admin."));
        });
    };
    return result;
}

mixin runApp!options;
