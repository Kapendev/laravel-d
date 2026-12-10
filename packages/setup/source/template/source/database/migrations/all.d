module database.migrations.all;

import laravel;

Migration[] migrations() {
    return [
        Migration("0001_01_01_000000_create_users_table", (Schema schema) {
            schema.create("users", (Blueprint table) {
                table.id();
                table.str("name");
                table.str("email").unique();
                table.timestamp("email_verified_at").nullable();
                table.str("password");
                table.rememberToken();
                table.timestamps();
            });
        }, (Schema schema) {
            schema.dropIfExists("users");
        }),
        Migration("0001_01_01_000001_create_cache_table", (Schema schema) {
            schema.create("cache", (Blueprint table) {
                table.str("key").primary();
                table.longText("value");
                table.integer("expiration").index();
            });
            schema.create("cache_locks", (Blueprint table) {
                table.str("key").primary();
                table.str("owner");
                table.integer("expiration").index();
            });
        }, (Schema schema) {
            schema.dropIfExists("cache_locks");
            schema.dropIfExists("cache");
        }),
        Migration("0001_01_01_000002_create_jobs_table", (Schema schema) {
            schema.create("jobs", (Blueprint table) {
                table.id();
                table.str("queue").index();
                table.longText("payload");
                table.integer("attempts");
                table.integer("reserved_at").nullable();
                table.integer("available_at");
                table.integer("created_at");
            });
        }, (Schema schema) {
            schema.dropIfExists("jobs");
        }),
    ];
}
