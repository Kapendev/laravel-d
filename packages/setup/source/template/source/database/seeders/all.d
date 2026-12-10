module database.seeders.all;

import laravel;
import laravel.query;
import app.models.user;
import database.factories.user;

/// The seeders, in the order `db:seed` runs them.
Seeder[] seeders() {
    return [
        Seeder("users", (Application app) {
            auto db = new PostgresConnection(app.env.get("DATABASE_URL"));
            scope (exit) db.close();

            auto user = userFactory().make((ref User u) {
                u.name = "Test User";
                u.email = "test@example.com";
            });
            // Seeding twice must not fail, so skip a user that exists.
            if (db.table("users").where("email", user.email).exists()) return;
            db.table("users").insert([
                "name": user.name,
                "email": user.email,
                "password": user.password,
                "created_at": user.createdAt.toISOExtString,
                "updated_at": user.updatedAt.toISOExtString,
            ]);
        }),
    ];
}
