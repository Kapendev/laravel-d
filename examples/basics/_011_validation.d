/// This example shows how to validate input with Laravel's rule strings.
/// Try: `curl -X POST localhost:8000/api/users -H 'Content-Type: application/json' -d '{"email": "nope", "age": 12}'`

import laravel;

Options options() {
    Options result;
    result.api = (Router route, Application app) {
        route.post("/users", (Request request) {
            // A failed rule throws a `ValidationException`. The application answers with 422 and the errors.
            auto data = request.validate([
                "name": "required|string|max:50",
                "email": "required|email",
                "age": "nullable|integer|between:18,120",
                "password": "required|min:8|confirmed",
                "role": "in:admin,editor,viewer",
            ], [
                // Messages are keyed by `rule` or `field.rule`.
                "age.between": "You must be an adult.",
            ]);
            // `data` only has the fields that have rules.
            return Response.json(props("created", data.get("email"), "age", data.getInt("age", -1)), 201);
        });
    };
    return result;
}

// Web routes work the same way. A failed rule redirects back to the form, and the `errors` prop of the
// next Inertia page has the first message of every field.
mixin runApp!options;
