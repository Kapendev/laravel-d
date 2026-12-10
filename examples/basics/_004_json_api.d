/// This example shows how to read JSON from a request and how to send JSON back.
/// Try: `curl -X POST localhost:8000/echo -H 'Content-Type: application/json' -d '{"name": "Ada"}'`

import laravel;

void routes(Router route) {
    // The `props` function builds a JSON object from key and value pairs.
    route.get("/hello/{name}", (Request request) {
        return Response.json(props("message", "Hello, " ~ request.param("name") ~ "!"));
    });

    route.post("/echo", (Request request) {
        auto data = request.json();
        if (("name" in data.object) is null) abort(422, "The name field is required.");
        return Response.json(props("received", data["name"]), 201);
    });
}

mixin runDemo!routes;
