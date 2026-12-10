// ---
// Copyright 2026 The laravel-d authors
// SPDX-License-Identifier: MIT
// ---

/// A PostgreSQL connection and the `Driver` that migrations use. It needs the libpq client library at run time.
///
/// Values always travel as parameters (`$1`, `$2`, ...) and never inside the SQL text, so they cannot change the query:
///
/// ```d
/// auto db = new PostgresConnection("postgres://postgres@127.0.0.1/laravel");
/// auto users = db.query("select id, name from users where email = $1", [email]);
/// ```
module laravel.postgres;

import core.stdc.string;
import core.sync.mutex;
import std.conv;
import laravel.bindings.libpq;
import laravel.db;
import laravel.internal;

/// A failed connection or query. `sqlState` is the five-letter SQLSTATE code, such as `23505` for a duplicate key.
class PostgresException : Exception {
    string sqlState;

    this(string message, string sqlState = "", string file = __FILE__, size_t line = __LINE__) {
        super(message, file, line);
        this.sqlState = sqlState;
    }
}

/// The rows of a query. Every value is text, and `isNull` tells a missing value from an empty one.
struct PostgresResult {
    string[] columns;
    string[][] rows;
    bool[][] nulls;
    /// How many rows an `insert`, `update` or `delete` changed.
    long affectedRows;

    /// Returns true if the value is SQL NULL.
    bool isNull(size_t row, size_t column) const {
        return nulls[row][column];
    }

    /// Returns a value of the first row by column name, or the fallback if there are no rows or the value is NULL.
    string first(string column, string fallback = "") const {
        if (rows.length == 0) return fallback;
        foreach (i, name; columns) {
            if (name == column) return nulls[0][i] ? fallback : rows[0][i];
        }
        return fallback;
    }
}

/// One connection. Calls from different threads take turns, so it is safe to share, but it is not a pool.
final class PostgresConnection {
    private PGconn* _handle;
    private Mutex _lock;

    /// Connects using a URL such as `postgres://user:password@host:5432/database` or libpq's `key=value` text.
    /// Throws `PostgresException` if libpq is missing or the connection fails.
    this(string connectionString) {
        if (!loadLibpq()) throw new PostgresException(libpqLoadError());
        _lock = new Mutex;
        if (connectionString.length == 0) throw new PostgresException("The database connection string is empty. Set DATABASE_URL.");
        _handle = PQconnectdb(cString(connectionString));
        if (_handle is null) throw new PostgresException("Could not allocate a PostgreSQL connection.");
        if (PQstatus(_handle) != CONNECTION_OK) {
            auto message = trim(text(PQerrorMessage(_handle)));
            PQfinish(_handle);
            _handle = null;
            throw new PostgresException("Could not connect to PostgreSQL: " ~ message);
        }
        PQsetClientEncoding(_handle, "UTF8");
        // The server sends notices such as "table does not exist, skipping". libpq would print them to stderr.
        PQsetNoticeProcessor(_handle, &ignoreNotice, null);
    }

    ~this() {
        close();
    }

    /// Closes the connection. Closing twice is fine.
    void close() {
        if (_handle !is null) {
            PQfinish(_handle);
            _handle = null;
        }
    }

    /// Returns true while the connection is open.
    bool isOpen() const {
        return _handle !is null;
    }

    /// Returns the server version as a number, for example 170002 for 17.2.
    int serverVersion() {
        synchronized (_lock) return PQserverVersion(openHandle);
    }

    /// Runs a query with parameters and returns its rows. A null parameter is sent as SQL NULL.
    PostgresResult query(string sql, string[] params = null) {
        synchronized (_lock) {
            auto result = run(sql, params);
            scope (exit) PQclear(result);
            return readResult(result);
        }
    }

    /// Runs a statement and returns how many rows it changed.
    long execute(string sql, string[] params = null) {
        synchronized (_lock) {
            auto result = run(sql, params);
            scope (exit) PQclear(result);
            return affectedRows(result);
        }
    }

    /// Runs the function inside a transaction. The transaction is saved if the function returns and undone if it throws.
    /// Other threads wait until it is over.
    void transaction(void delegate(PostgresConnection) work) {
        synchronized (_lock) {
            begin();
            try {
                work(this);
                commit();
            } catch (Exception e) {
                rollback();
                throw e;
            }
        }
    }

    /// Starts a transaction.
    void begin() { execute("begin"); }
    /// Saves the transaction.
    void commit() { execute("commit"); }
    /// Undoes the transaction.
    void rollback() { execute("rollback"); }

    private PGconn* openHandle() {
        if (_handle is null) throw new PostgresException("The PostgreSQL connection is closed.");
        return _handle;
    }

    /// Sends the query and returns the result if it succeeded. The caller clears it.
    private PGresult* run(string sql, string[] params) {
        auto handle = openHandle;
        PGresult* result;
        if (params.length == 0) {
            // `PQexec` also accepts several statements in one text.
            result = PQexec(handle, cString(sql));
        } else {
            auto values = new const(char)*[params.length];
            foreach (i, value; params) values[i] = value is null ? null : cString(value);
            result = PQexecParams(handle, cString(sql), cast(int) params.length, null, values.ptr, null, null, 0);
        }
        if (result is null) throw new PostgresException("PostgreSQL: " ~ trim(text(PQerrorMessage(handle))));
        auto status = PQresultStatus(result);
        if (status == PGRES_COMMAND_OK || status == PGRES_TUPLES_OK || status == PGRES_EMPTY_QUERY) return result;

        auto message = trim(text(PQresultErrorMessage(result)));
        auto state = text(PQresultErrorField(result, PG_DIAG_SQLSTATE));
        PQclear(result);
        throw new PostgresException(message, state);
    }
}

// --- Migrations

/// The `Driver` for PostgreSQL. It keeps the list of migrations that ran in a table (`migrations` by default).
final class PostgresDriver : Driver {
    PostgresConnection connection;
    private string _table;

    /// Connects, and creates the ledger table if it does not exist.
    this(string connectionString, string table = "migrations") {
        this(new PostgresConnection(connectionString), table);
    }

    /// Uses an existing connection.
    this(PostgresConnection connection, string table = "migrations") {
        this.connection = connection;
        _table = quoteIdentifier(table);
        connection.execute("create table if not exists " ~ _table
            ~ " (id serial primary key, migration varchar(255) not null unique, batch integer not null default 1)");
        // Ledgers made before batches existed.
        connection.execute("alter table " ~ _table ~ " add column if not exists batch integer not null default 1");
    }

    void execute(string sql) {
        connection.execute(sql);
    }

    string[] ranMigrations() {
        string[] names;
        foreach (row; connection.query("select migration from " ~ _table ~ " order by id").rows) names ~= row[0];
        return names;
    }

    void recordMigration(string name, int batch) {
        connection.execute("insert into " ~ _table ~ " (migration, batch) values ($1, $2)", [name, batch.to!string]);
    }

    void forgetMigration(string name) {
        connection.execute("delete from " ~ _table ~ " where migration = $1", [name]);
    }

    int lastBatch() {
        auto result = connection.query("select coalesce(max(batch), 0) as last from " ~ _table);
        return result.first("last", "0").to!int;
    }

    string[] migrationsInBatch(int batch) {
        string[] names;
        foreach (row; connection.query("select migration from " ~ _table ~ " where batch = $1 order by id", [batch.to!string]).rows) {
            names ~= row[0];
        }
        return names;
    }

    void begin() { connection.begin(); }
    void commit() { connection.commit(); }
    void rollback() { connection.rollback(); }
}

/// Quotes a table or column name. Use it for names that come from outside the program.
string quoteIdentifier(string name) {
    string result = "\"";
    foreach (c; name) {
        if (c == '"') result ~= '"';
        result ~= c;
    }
    return result ~ "\"";
}

// --- Helpers

private extern (C) void ignoreNotice(void* argument, const(char)* message) nothrow @nogc {}

/// Copies the text and ends it with a zero, the way C wants it. Text with a zero inside would be cut short, so it is refused.
private const(char)* cString(string value) {
    foreach (c; value) {
        if (c == '\0') throw new PostgresException("SQL text and values cannot contain a zero byte.");
    }
    return (value ~ '\0').ptr;
}

private string text(const(char)* value) {
    return value is null ? "" : value[0 .. strlen(value)].idup;
}

private PostgresResult readResult(PGresult* result) {
    PostgresResult data;
    auto columnCount = PQnfields(result);
    auto rowCount = PQntuples(result);
    foreach (c; 0 .. columnCount) data.columns ~= text(PQfname(result, c));
    foreach (r; 0 .. rowCount) {
        string[] row;
        bool[] nullRow;
        foreach (c; 0 .. columnCount) {
            auto isNull = PQgetisnull(result, r, c) == 1;
            nullRow ~= isNull;
            row ~= isNull ? "" : PQgetvalue(result, r, c)[0 .. PQgetlength(result, r, c)].idup;
        }
        data.rows ~= row;
        data.nulls ~= nullRow;
    }
    data.affectedRows = affectedRows(result);
    return data;
}

private long affectedRows(PGresult* result) {
    auto count = text(PQcmdTuples(result));
    try return count.length ? count.to!long : 0;
    catch (ConvException) return 0;
}

// --- Tests

// Quoting.
unittest {
    assert(quoteIdentifier("users") == `"users"` && quoteIdentifier(`a"b`) == `"a""b"`);
}

// A missing library is a clear error.
unittest {
    if (isLibpqLoaded()) return;
    try {
        new PostgresConnection("postgres://localhost/x");
    } catch (PostgresException e) {
        assert(e.msg.length > 0);
    }
}

// The rest needs a server. Set LARAVEL_D_TEST_DATABASE_URL to run it, for example
// `postgres://postgres:password@127.0.0.1:5432/laravel`. The test creates and drops its own tables.
unittest {
    import std.stdio;
    auto url = getEnvironment("LARAVEL_D_TEST_DATABASE_URL");
    if (url.length == 0) {
        stderr.writeln("[postgres] Skipped: LARAVEL_D_TEST_DATABASE_URL is not set.");
        return;
    }
    auto db = new PostgresConnection(url);
    scope (exit) db.close();
    assert(db.serverVersion > 100000);

    // Values and NULL travel as parameters.
    db.execute(`drop table if exists laravel_d_test`);
    db.execute(`create table laravel_d_test (id serial primary key, name text, note text)`);
    assert(db.execute(`insert into laravel_d_test (name, note) values ($1, $2)`, ["Robert'); drop table laravel_d_test;--", null]) == 1);
    auto found = db.query(`select name, note from laravel_d_test where name = $1`, ["Robert'); drop table laravel_d_test;--"]);
    assert(found.rows.length == 1 && found.isNull(0, 1) && !found.isNull(0, 0));
    assert(found.first("name") == "Robert'); drop table laravel_d_test;--" && found.first("note", "none") == "none");
    assert(db.query(`select count(*) as n from laravel_d_test`).first("n") == "1");

    // Errors carry the SQLSTATE.
    try {
        db.execute(`insert into laravel_d_test (id, name) values (1, 'a'), (1, 'b')`);
        assert(0);
    } catch (PostgresException e) {
        assert(e.sqlState == "23505");
    }

    // Transactions are undone when the function throws.
    try {
        db.transaction((PostgresConnection c) {
            c.execute(`insert into laravel_d_test (name) values ('inside')`);
            throw new Exception("stop");
        });
    } catch (Exception e) {
        assert(e.msg == "stop");
    }
    assert(db.query(`select 1 from laravel_d_test where name = 'inside'`).rows.length == 0);
    db.transaction((PostgresConnection c) { c.execute(`insert into laravel_d_test (name) values ('kept')`); });
    assert(db.query(`select 1 from laravel_d_test where name = 'kept'`).rows.length == 1);
    db.execute(`drop table laravel_d_test`);

    // The migrator: it runs once, and a failing migration leaves nothing behind.
    db.execute(`drop table if exists laravel_d_test_migrations`);
    db.execute(`drop table if exists laravel_d_posts`);
    auto driver = new PostgresDriver(db, "laravel_d_test_migrations");
    auto migrations = [
        Migration("1_create_posts", (Schema schema) {
            schema.create("laravel_d_posts", (Blueprint table) {
                table.id();
                table.str("title");
                table.str("slug").unique();
                table.timestamps();
            });
        }),
        Migration("2_broken", (Schema schema) {
            schema.create("laravel_d_half", (Blueprint table) { table.id(); });
            schema.drop("laravel_d_does_not_exist");
        }),
    ];
    try {
        new Migrator(driver, migrations).run();
        assert(0);
    } catch (PostgresException e) {
        assert(e.sqlState == "42P01");
    }
    assert(driver.ranMigrations() == ["1_create_posts"]);
    assert(db.query(`select to_regclass('laravel_d_half') is null as missing`).first("missing") == "t");
    assert(new Migrator(driver, migrations[0 .. 1]).run().length == 0);
    assert(db.execute(`insert into laravel_d_posts (title, slug) values ('Hi', 'hi')`) == 1);
    db.execute(`drop table laravel_d_posts`);
    db.execute(`drop table laravel_d_test_migrations`);
}
