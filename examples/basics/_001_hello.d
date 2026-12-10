/// This example serves as a classic hello world program, introducing the structure of a laravel-d program.

import laravel;

// Called once at startup to describe the application.
Options options() {
    Options result;
    result.web = (Router route, Application app) {
        route.get("/", (Request request) => Response.text("Hello world!"));
    };
    return result;
}

// Creates a main function that runs the application.
// Without arguments the server starts on http://127.0.0.1:8000.
// Try `./app list` to see the available commands.
mixin runApp!options;
