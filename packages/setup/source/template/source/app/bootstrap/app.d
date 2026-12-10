module app.bootstrap.app;

import laravel;
import inertia = laravel.inertia;

import app.commands.all;
import app.config.cors;
import app.http.middleware.handle_inertia_requests;
import app.listeners.all;
import api = app.routes.api;
import channels = app.routes.channels;
import web = app.routes.web;
import database.migrations.all;
import database.seeders.all;
import laravel.postgres;

Options options() {
    Options o;
    o.web = (Router route, Application app) => web.routes(route, app);
    o.api = (Router route, Application app) => api.routes(route, app);
    o.channels = (Channels channel, Application app) => channels.routes(channel);
    o.health = "/up";
    o.middleware = (MiddlewareStack m, Application app) {
        m.web ~= handleInertiaRequests(app);
    };
    o.cors = cors();
    o.commands = commands();
    o.schedule = (Schedule s) => schedule(s);
    o.listeners = (EventDispatcher e) => listeners(e);
    o.migrations = migrations();
    o.seeders = seeders();
    // The connection is made when a command needs it, so the app starts without a database.
    o.database = (Application app) => new PostgresDriver(app.env.get("DATABASE_URL"));
    return o;
}
