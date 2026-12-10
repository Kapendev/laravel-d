/// This example shows how to test an application without starting a server.
/// Run it with `ldc2 -unittest -main -I=source examples/basics/_010_testing.d` (or `dmd`).

import laravel;
import laravel.testing;

Options options() {
    Options result;
    result.web = (Router route, Application app) {
        route.get("/", (Request request) => Response.text("Hello world!"));
        route.get("/users/{id}", (Request request) => Response.json(props("id", request.param("id"))));
    };
    return result;
}

// The test client sends requests straight into the application and keeps cookies like a browser.
unittest {
    auto client = new TestClient(createTestApplication(options()));
    client.get("/").assertOk().assertSee("Hello");
    client.get("/users/7").assertOk().assertJson(props("id", "7"));
    client.get("/missing").assertNotFound();
}
