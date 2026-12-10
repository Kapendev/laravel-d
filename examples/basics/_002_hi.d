/// This example serves as a classic hello world program, introducing the structure of a laravel-d program.
/// The goal here compared to `_001_hello.d` is to keep the example as compact as possible.

import laravel;

void routes(Router route) {
    route.get("/", (Request request) => Response.text("Hello world!"));
}

// There is also a `runApp` mixin for cases that need all the options.
// Example: `mixin runApp!options`
mixin runDemo!routes;
