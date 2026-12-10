module app.handlers.welcome;

import laravel;
import inertia = laravel.inertia;

Response show(Request r) {
    return inertia.render(r, "Welcome", props("laravelVersion", laravelVersion));
}
