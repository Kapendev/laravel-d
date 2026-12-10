module tests.app;

import laravel.testing;
import app.bootstrap.app;

TestClient newClient() {
    return new TestClient(createTestApplication(options()));
}
