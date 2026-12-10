/// This example shows how to describe tables with the schema builder.
/// Run `./app migrate --pretend` to print the SQL. No database is needed.

import laravel;

Options options() {
    Options result;
    result.migrations = [
        Migration("2026_01_01_000000_create_posts_table", (Schema schema) {
            schema.create("posts", (Blueprint table) {
                table.id();
                table.str("title");
                table.str("slug").unique();
                table.longText("body");
                table.boolean("is_published").defaultValue("false");
                table.timestamps();
            });
        }),
    ];
    // To run migrations for real, provide a `Driver` for your database:
    // result.database = (Application app) => new MyPostgresDriver(app.env.get("DATABASE_URL"));
    return result;
}

mixin runApp!options;
