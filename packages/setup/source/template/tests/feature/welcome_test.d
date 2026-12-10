module tests.feature.welcome_test;

import laravel;
import tests.app;

// The welcome page renders.
unittest {
    newClient().get("/").assertOk().assertInertia("Welcome").assertProp("laravelVersion", laravelVersion);
}

// Unknown routes render the error page with a 404.
unittest {
    newClient().get("/nope").assertStatus(404).assertInertia("Error");
}

// The health check responds.
unittest {
    newClient().get("/up").assertOk().assertSee("OK");
}

// Public files are served, and traversal is refused.
unittest {
    auto client = newClient();
    client.get("/favicon.ico").assertOk().assertHeader("Content-Type", "image/x-icon");
    client.get("/%2e%2e/.env.example").assertStatus(404);
    client.get("/.env").assertStatus(404);
}
