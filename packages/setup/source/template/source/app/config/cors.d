module app.config.cors;

import laravel;

CorsConfig cors() {
    CorsConfig c;
    c.paths = ["api/*"];
    c.origins = ["*"];
    c.methods = ["*"];
    c.headers = ["*"];
    c.credentials = false;
    c.maxAge = 0;
    return c;
}
