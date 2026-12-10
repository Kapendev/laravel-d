module tests.feature.api_test;

import laravel;
import tests.app;

// The API reports Laravel's version.
unittest {
    newClient().getJson("/api/version").assertOk().assertJson(props("laravel", laravelVersion));
}

// API errors are JSON.
unittest {
    newClient().getJson("/api/missing").assertNotFound().assertJson(props("message", "Not Found"));
}

// API routes are exempt from CSRF, web routes are not.
unittest {
    auto client = newClient();
    client.postJson("/api/version", props()).assertStatus(405);
    client.post("/").assertStatus(405);
}
