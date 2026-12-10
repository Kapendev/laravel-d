// ---
// Copyright 2026 The laravel-d authors
// SPDX-License-Identifier: MIT
// ---

/// Schema builder, migrations and the driver interface.
///
/// laravel-d ships no network database driver. The migrator talks to a `Driver`; provide one
/// for your database (see `PretendDriver` and `MemoryDriver` for reference implementations).
module laravel.db;

import std.conv;
import laravel.internal;

/// A database connection as the migrator sees it.
interface Driver {
    /// Runs one SQL statement.
    void execute(string sql);
    /// Returns the names of the migrations that have run, in the order they ran.
    string[] ranMigrations();
    /// Remembers that a migration has run. Migrations that run together share a batch number.
    void recordMigration(string name, int batch);
    /// Forgets a migration after it was rolled back.
    void forgetMigration(string name);
    /// Returns the number of the last batch, or 0 if nothing has run.
    int lastBatch();
    /// Returns the migrations of a batch, in the order they ran.
    string[] migrationsInBatch(int batch);
    /// Starts a transaction. The migrator runs every migration in one, so a failed migration leaves nothing behind.
    void begin();
    /// Saves the transaction.
    void commit();
    /// Undoes the transaction.
    void rollback();
}

/// Collects SQL instead of running it (`migrate --pretend`). Also usable in tests.
final class PretendDriver : Driver {
    string[] statements;
    private string[] _names;
    private int[] _batches;

    void execute(string sql) { statements ~= sql; }
    string[] ranMigrations() { return _names.dup; }

    void recordMigration(string name, int batch) {
        _names ~= name;
        _batches ~= batch;
    }

    void forgetMigration(string name) {
        foreach (i, candidate; _names) {
            if (candidate == name) {
                _names = _names[0 .. i] ~ _names[i + 1 .. $];
                _batches = _batches[0 .. i] ~ _batches[i + 1 .. $];
                return;
            }
        }
    }

    int lastBatch() {
        int last = 0;
        foreach (batch; _batches) {
            if (batch > last) last = batch;
        }
        return last;
    }

    string[] migrationsInBatch(int batch) {
        string[] result;
        foreach (i, name; _names) {
            if (_batches[i] == batch) result ~= name;
        }
        return result;
    }

    void begin() {}
    void commit() {}
    void rollback() {}
}

/// The logical type of a column. Each grammar maps it to a database type.
enum ColumnType : ubyte {
    id,
    str,
    text,
    longText,
    integer,
    bigInteger,
    boolean,
    timestamp,
}

final class Column {
    string name;
    ColumnType type;
    int _length = 255;
    bool _isNullable;
    bool _isUnique;
    bool _isIndexed;
    bool _isPrimary;
    string _defaultValue;

    this(string name, ColumnType type) { this.name = name; this.type = type; }

    /// Allows NULL values.
    Column nullable() { _isNullable = true; return this; }
    /// Adds a unique index.
    Column unique() { _isUnique = true; return this; }
    /// Adds a plain index.
    Column index() { _isIndexed = true; return this; }
    /// Makes the column the primary key.
    Column primary() { _isPrimary = true; return this; }
    /// Sets the maximum length of a string column.
    Column length(int value) { _length = value; return this; }
    /// Sets a raw SQL default expression, for example `"0"` or `"CURRENT_TIMESTAMP"`.
    Column defaultValue(string sqlExpr) { _defaultValue = sqlExpr; return this; }
}

/// Describes a table. Method names mirror Laravel's `Blueprint`, except `str` (string).
final class Blueprint {
    string table;
    Column[] columns;

    this(string table) { this.table = table; }

    private Column add(string name, ColumnType type) {
        auto c = new Column(name, type);
        columns ~= c;
        return c;
    }

    /// Adds an auto-incrementing primary key.
    Column id(string name = "id")              { return add(name, ColumnType.id); }
    /// Adds a string column (`varchar`).
    Column str(string name)                { return add(name, ColumnType.str); }
    /// Adds a text column.
    Column text(string name)                   { return add(name, ColumnType.text); }
    /// Adds a long text column.
    Column longText(string name)               { return add(name, ColumnType.longText); }
    /// Adds an integer column.
    Column integer(string name)                { return add(name, ColumnType.integer); }
    /// Adds a big integer column.
    Column bigInteger(string name)             { return add(name, ColumnType.bigInteger); }
    /// Adds a boolean column.
    Column boolean(string name)               { return add(name, ColumnType.boolean); }
    /// Adds a timestamp column.
    Column timestamp(string name)              { return add(name, ColumnType.timestamp); }

    /// Adds nullable `created_at` and `updated_at` columns.
    void timestamps() {
        timestamp("created_at").nullable();
        timestamp("updated_at").nullable();
    }

    /// Adds a nullable `remember_token` column.
    Column rememberToken() { return str("remember_token").length(100).nullable(); }
}

/// PostgreSQL SQL generation.
string[] compileCreate(Blueprint t) {
    string[] defs;
    string[] after;
    foreach (c; t.columns) {
        string def = quote(c.name) ~ " " ~ sqlType(c);
        if (c.type == ColumnType.id) def ~= " primary key";
        else {
            if (c._isPrimary) def ~= " primary key";
            if (!c._isNullable && !c._isPrimary) def ~= " not null";
            if (c._defaultValue.length) def ~= " default " ~ c._defaultValue;
        }
        defs ~= def;
        if (c._isUnique)
            after ~= "create unique index " ~ quote(t.table ~ "_" ~ c.name ~ "_unique")
                ~ " on " ~ quote(t.table) ~ " (" ~ quote(c.name) ~ ")";
        if (c._isIndexed)
            after ~= "create index " ~ quote(t.table ~ "_" ~ c.name ~ "_index")
                ~ " on " ~ quote(t.table) ~ " (" ~ quote(c.name) ~ ")";
    }
    return ["create table " ~ quote(t.table) ~ " (" ~ defs.joinBy(", ") ~ ")"] ~ after;
}

private string quote(string identifier) {
    return "\"" ~ identifier.replaceText("\"", "\"\"") ~ "\"";
}

private string sqlType(Column c) {
    final switch (c.type) {
    case ColumnType.id: return "bigserial";
    case ColumnType.str: return "varchar(" ~ c._length.to!string ~ ")";
    case ColumnType.text, ColumnType.longText: return "text";
    case ColumnType.integer: return "integer";
    case ColumnType.bigInteger: return "bigint";
    case ColumnType.boolean: return "boolean";
    case ColumnType.timestamp: return "timestamp(0) without time zone";
    }
}

/// Entry point for schema changes inside a migration.
final class Schema {
    private Driver driver;
    this(Driver d) { driver = d; }

    /// Creates a table.
    void create(string table, void delegate(Blueprint) define) {
        auto bp = new Blueprint(table);
        define(bp);
        foreach (statement; compileCreate(bp)) driver.execute(statement);
    }

    /// Drops a table.
    void drop(string table) { driver.execute("drop table " ~ quote(table)); }
    /// Drops a table if it exists.
    void dropIfExists(string table) { driver.execute("drop table if exists " ~ quote(table)); }
}

/// A change to the database. `down` undoes it and is optional, but a migration without it cannot be rolled back.
struct Migration {
    string name;
    void delegate(Schema) up;
    void delegate(Schema) down;
}

final class Migrator {
    /// Called after each migration was saved. The `migrate` command uses it to show progress.
    void delegate(string name) onRan;
    /// Called after each migration was undone.
    void delegate(string name) onRolledBack;
    private Driver driver;
    private Migration[] migrations;

    this(Driver driver, Migration[] migrations) {
        this.driver = driver;
        this.migrations = migrations.dup;
    }

    /// Names of migrations not yet recorded as run, in order.
    string[] pending() {
        auto ran = driver.ranMigrations();
        string[] result;
        foreach (m; migrations) if (!ran.contains(m.name)) result ~= m.name;
        return result;
    }

    /// Runs every pending migration in one batch. Returns the names that were run.
    string[] run() {
        string[] ran;
        auto batch = driver.lastBatch() + 1;
        foreach (m; migrations) {
            if (driver.ranMigrations().contains(m.name)) continue;
            transaction(() {
                m.up(new Schema(driver));
                driver.recordMigration(m.name, batch);
            });
            ran ~= m.name;
            if (onRan !is null) onRan(m.name);
        }
        return ran;
    }

    /// Undoes the last `batches` batches, newest migration first. Returns the names that were rolled back.
    /// Throws before changing anything if one of them has no `down`.
    string[] rollback(int batches = 1) {
        // Look everything up first, so a missing `down` is found before the first table is dropped.
        Migration[] plan;
        auto last = driver.lastBatch();
        foreach (batch; 0 .. batches) {
            if (last - batch < 1) break;
            auto names = driver.migrationsInBatch(last - batch);
            foreach_reverse (name; names) plan ~= find(name);
        }
        foreach (m; plan) {
            if (m.down is null) throw new Exception("The migration " ~ m.name ~ " has no `down`, so it cannot be rolled back.");
        }
        string[] undone;
        foreach (m; plan) {
            transaction(() {
                m.down(new Schema(driver));
                driver.forgetMigration(m.name);
            });
            undone ~= m.name;
            if (onRolledBack !is null) onRolledBack(m.name);
        }
        return undone;
    }

    /// Undoes every migration that ran.
    string[] reset() {
        return rollback(int.max);
    }

    private Migration find(string name) {
        foreach (m; migrations) {
            if (m.name == name) return m;
        }
        throw new Exception("The migration " ~ name ~ " ran before, but it is not in the list of migrations anymore.");
    }

    /// Runs the work in a transaction. A failure undoes it.
    private void transaction(void delegate() work) {
        driver.begin();
        try {
            work();
            driver.commit();
        } catch (Exception e) {
            driver.rollback();
            throw e;
        }
    }
}

unittest {
    auto driver = new PretendDriver;
    auto migrator = new Migrator(driver, [Migration("0001_create_users_table", (Schema s) {
        s.create("users", (Blueprint t) {
            t.id();
            t.str("email").unique();
            t.timestamp("email_verified_at").nullable();
            t.timestamps();
        });
    })]);
    assert(migrator.pending() == ["0001_create_users_table"]);
    assert(migrator.run().length == 1);
    assert(migrator.pending().length == 0);
    assert(migrator.run().length == 0);
    assert(driver.statements[0] ==
        `create table "users" ("id" bigserial primary key, "email" varchar(255) not null, `
        ~ `"email_verified_at" timestamp(0) without time zone, "created_at" timestamp(0) without time zone, `
        ~ `"updated_at" timestamp(0) without time zone)`, driver.statements[0]);
    assert(driver.statements[1] == `create unique index "users_email_unique" on "users" ("email")`);
}

// Batches and rollbacks.
unittest {
    auto driver = new PretendDriver;
    string[] log;
    Migration make(string name, bool withDown) {
        return Migration(name, (Schema schema) { schema.create(name, (Blueprint table) { table.id(); }); },
            withDown ? (Schema schema) { schema.drop(name); } : null);
    }
    auto first = [make("a", true), make("b", true)];
    new Migrator(driver, first).run();
    new Migrator(driver, first ~ [make("c", true)]).run();
    assert(driver.lastBatch() == 2 && driver.migrationsInBatch(1) == ["a", "b"] && driver.migrationsInBatch(2) == ["c"]);

    auto all = first ~ [make("c", true)];
    assert(new Migrator(driver, all).rollback() == ["c"] && driver.lastBatch() == 1);
    assert(new Migrator(driver, all).rollback() == ["b", "a"] && driver.lastBatch() == 0);
    assert(new Migrator(driver, all).rollback().length == 0);

    // A migration without `down` stops the rollback before anything changes.
    new Migrator(driver, [make("x", true), make("y", false)]).run();
    try {
        new Migrator(driver, [make("x", true), make("y", false)]).reset();
        assert(0);
    } catch (Exception e) {
        assert(driver.ranMigrations() == ["x", "y"]);
    }
    assert(new Migrator(driver, [make("x", true), make("y", true)]).reset() == ["y", "x"]);
}
