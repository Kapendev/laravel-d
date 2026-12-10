// ---
// Copyright 2026 The laravel-d authors
// SPDX-License-Identifier: MIT
// ---

/// A small query builder for PostgreSQL, in the style of Laravel's: `db.table("users").where("active", "true").get()`.
///
/// Values always become parameters (`$1`, `$2`, ...). Table names, column names and operators are checked and quoted,
/// so none of them can carry SQL. For anything this builder cannot say, use `PostgresConnection.query` with your own SQL.
///
/// Every value is text, which PostgreSQL converts to the type of the column: `where("age", ">", "18")` works.
module laravel.query;

import std.conv;
import laravel.internal;
public import laravel.postgres;

/// Starts a query on a table. The name can have a schema: `"public.users"`.
Query table(PostgresConnection connection, string name) {
    return new Query(connection, name);
}

/// Quotes a table or column name. A dot separates a schema or table from the name, and `*` stays as it is.
/// Anything that is not a plain name (spaces, quotes, parentheses, semicolons) is refused.
string quoteName(string name) {
    if (name.length == 0) throw new Exception("A table or column name cannot be empty.");
    string result;
    foreach (i, part; name.splitBy('.')) {
        if (part.length == 0) throw new Exception("The name [" ~ name ~ "] has an empty part.");
        if (part == "*") {
            result ~= (i ? ".*" : "*");
            continue;
        }
        foreach (c; part) {
            auto isWordChar = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_';
            if (!isWordChar) throw new Exception("The name [" ~ name ~ "] can only have letters, digits and underscores.");
        }
        result ~= (i ? "." : "") ~ quoteIdentifier(part);
    }
    return result;
}

private immutable operators = ["=", "<>", "!=", "<", "<=", ">", ">=", "like", "not like", "ilike", "not ilike"];

/// One condition. `sql` has `?` where a value goes.
private struct Condition {
    string sql;
    string[] values;
    bool isOr;
}

final class Query {
    private PostgresConnection _connection;
    private string _table;
    private string[] _columns;
    private Condition[] _conditions;
    private string[] _orders;
    private long _limit = -1;
    private long _offset = -1;
    private bool _isUnrestricted;

    this(PostgresConnection connection, string table) {
        _connection = connection;
        _table = quoteName(table);
    }

    // --- Building

    /// Chooses the columns. The default is all of them.
    Query select(string[] columns...) {
        _columns = null;
        foreach (column; columns) _columns ~= quoteName(column);
        return this;
    }

    /// Adds `column = value`. Conditions are joined with `and`.
    Query where(string column, string value) {
        return where(column, "=", value);
    }

    /// Adds `column operator value`.
    /// The operator is one of `=`, `<>`, `!=`, `<`, `<=`, `>`, `>=`, `like`, `not like`, `ilike` and `not ilike`.
    Query where(string column, string op, string value) {
        _conditions ~= Condition(quoteName(column) ~ " " ~ checkOperator(op) ~ " ?", [value], false);
        return this;
    }

    /// Like `where`, but joined with `or`.
    Query orWhere(string column, string value) {
        return orWhere(column, "=", value);
    }

    /// Like `where`, but joined with `or`.
    Query orWhere(string column, string op, string value) {
        _conditions ~= Condition(quoteName(column) ~ " " ~ checkOperator(op) ~ " ?", [value], true);
        return this;
    }

    /// Adds `column is null`.
    Query whereNull(string column) {
        _conditions ~= Condition(quoteName(column) ~ " is null", null, false);
        return this;
    }

    /// Adds `column is not null`.
    Query whereNotNull(string column) {
        _conditions ~= Condition(quoteName(column) ~ " is not null", null, false);
        return this;
    }

    /// Adds `column in (...)`. An empty list matches nothing.
    Query whereIn(string column, string[] values) {
        if (values.length == 0) {
            _conditions ~= Condition("false", null, false);
        } else {
            string[] holders;
            foreach (_; values) holders ~= "?";
            _conditions ~= Condition(quoteName(column) ~ " in (" ~ holders.joinBy(", ") ~ ")", values.dup, false);
        }
        return this;
    }

    /// Sorts the rows. Call it again to sort by more columns.
    Query orderBy(string column, bool isDescending = false) {
        _orders ~= quoteName(column) ~ (isDescending ? " desc" : " asc");
        return this;
    }

    /// Returns at most this many rows.
    Query limit(long count) {
        if (count < 0) throw new Exception("The limit cannot be negative.");
        _limit = count;
        return this;
    }

    /// Skips this many rows.
    Query offset(long count) {
        if (count < 0) throw new Exception("The offset cannot be negative.");
        _offset = count;
        return this;
    }

    /// Allows `update` and `del` without a `where`, which changes every row of the table.
    Query unrestricted() {
        _isUnrestricted = true;
        return this;
    }

    // --- Reading

    /// Returns the rows.
    PostgresResult get() {
        auto compiled = compile(selectSql());
        return _connection.query(compiled.sql, compiled.values);
    }

    /// Returns the first row (as a result with one row, or none).
    PostgresResult first() {
        auto copy = clone();
        copy._limit = 1;
        return copy.get();
    }

    /// Returns a column of the first row, or the fallback.
    string value(string column, string fallback = "") {
        auto copy = clone();
        copy._columns = [quoteName(column)];
        auto found = copy.first();
        if (found.rows.length == 0 || found.nulls[0][0]) return fallback;
        return found.rows[0][0];
    }

    /// Counts the rows that match.
    long count() {
        auto copy = clone();
        copy._columns = ["count(*) as aggregate"];
        copy._orders = null;
        copy._limit = -1;
        copy._offset = -1;
        auto compiled = copy.compile(copy.selectSql());
        return _connection.query(compiled.sql, compiled.values).first("aggregate", "0").to!long;
    }

    /// Returns true if at least one row matches.
    bool exists() {
        auto compiled = compile("select exists (select 1 from " ~ _table ~ whereSql() ~ ") as found");
        return _connection.query(compiled.sql, compiled.values).first("found") == "t";
    }

    // --- Writing

    /// Inserts a row and returns it with the values the database made, such as the `id`.
    /// A null value is stored as NULL. The columns are inserted in alphabetical order.
    PostgresResult insert(string[string] values) {
        auto compiled = insertSql(values);
        return _connection.query(compiled.sql, compiled.values);
    }

    /// Inserts a row and returns the value of its `id` column.
    string insertGetId(string[string] values, string idColumn = "id") {
        return insert(values).first(idColumn);
    }

    /// Changes the rows that match and returns how many there were. It needs a `where`, or `unrestricted()`.
    long update(string[string] values) {
        auto compiled = updateSql(values);
        return _connection.execute(compiled.sql, compiled.values);
    }

    /// Deletes the rows that match and returns how many there were. It needs a `where`, or `unrestricted()`.
    long del() {
        auto compiled = deleteSql();
        return _connection.execute(compiled.sql, compiled.values);
    }

    // --- SQL

    /// The SQL of `get`, for debugging and tests.
    string toSql() {
        return compile(selectSql()).sql;
    }

    /// The parameters of `get`, in order.
    string[] parameters() {
        return compile(selectSql()).values;
    }

    private struct Compiled {
        string sql;
        string[] values;
    }

    private string selectSql() {
        auto sql = "select " ~ (_columns.length ? _columns.joinBy(", ") : "*") ~ " from " ~ _table ~ whereSql();
        if (_orders.length) sql ~= " order by " ~ _orders.joinBy(", ");
        if (_limit >= 0) sql ~= " limit " ~ _limit.to!string;
        if (_offset >= 0) sql ~= " offset " ~ _offset.to!string;
        return sql;
    }

    private string whereSql() {
        if (_conditions.length == 0) return "";
        string sql = " where ";
        foreach (i, condition; _conditions) {
            if (i != 0) sql ~= condition.isOr ? " or " : " and ";
            sql ~= condition.sql;
        }
        return sql;
    }

    private Compiled insertSql(string[string] values) {
        if (values.length == 0) throw new Exception("There is nothing to insert.");
        auto names = values.sortedKeys;
        string[] quoted;
        string[] holders;
        string[] data;
        foreach (i, name; names) {
            quoted ~= quoteName(name);
            holders ~= "$" ~ (i + 1).to!string;
            data ~= values[name];
        }
        return Compiled("insert into " ~ _table ~ " (" ~ quoted.joinBy(", ") ~ ") values (" ~ holders.joinBy(", ") ~ ") returning *", data);
    }

    private Compiled updateSql(string[string] values) {
        if (values.length == 0) throw new Exception("There is nothing to update.");
        requireCondition("update");
        auto names = values.sortedKeys;
        string[] assignments;
        string[] data;
        foreach (i, name; names) {
            assignments ~= quoteName(name) ~ " = $" ~ (i + 1).to!string;
            data ~= values[name];
        }
        auto where = compile("update " ~ _table ~ " set " ~ assignments.joinBy(", ") ~ whereSql(), data);
        return where;
    }

    private Compiled deleteSql() {
        requireCondition("delete");
        return compile("delete from " ~ _table ~ whereSql());
    }

    private void requireCondition(string verb) {
        if (_conditions.length == 0 && !_isUnrestricted) {
            throw new Exception("Refusing to " ~ verb ~ " every row of " ~ _table
                ~ ". Add a `where`, or call `unrestricted()` if you mean it.");
        }
    }

    /// Replaces the `?` of the conditions with `$1`, `$2`, ... and collects their values. `before` are values already used.
    private Compiled compile(string sql, string[] before = null) {
        string[] values = before.dup;
        string result;
        size_t next = 0;
        // The `?` only appear in the conditions this class wrote, never in the values, so a plain scan is enough.
        foreach (c; sql) {
            if (c == '?') {
                values ~= conditionValue(next);
                result ~= "$" ~ values.length.to!string;
                next += 1;
            } else {
                result ~= c;
            }
        }
        return Compiled(result, values);
    }

    /// The nth value of the conditions, in the order the `?` appear.
    private string conditionValue(size_t index) {
        size_t seen = 0;
        foreach (condition; _conditions) {
            if (index < seen + condition.values.length) return condition.values[index - seen];
            seen += condition.values.length;
        }
        throw new Exception("A query has more placeholders than values.");
    }

    private Query clone() {
        auto copy = new Query(_connection, "t");
        copy._table = _table;
        copy._columns = _columns.dup;
        copy._conditions = _conditions.dup;
        copy._orders = _orders.dup;
        copy._limit = _limit;
        copy._offset = _offset;
        copy._isUnrestricted = _isUnrestricted;
        return copy;
    }
}

private string checkOperator(string op) {
    auto lower = op.toLowerAscii;
    if (!operators.contains(lower)) throw new Exception("The operator [" ~ op ~ "] is not allowed.");
    return lower;
}

// --- Tests

// A query with no database behind it, to look at the SQL.
private Query testQuery(string table) {
    return new Query(null, table);
}

// Selecting.
unittest {
    assert(testQuery("users").toSql() == `select * from "users"`);
    auto query = testQuery("public.users").select("id", "users.name").where("email", "ada@example.com").where("age", ">=", "18")
        .orWhere("role", "admin").whereNull("deleted_at").orderBy("name").orderBy("id", true).limit(10).offset(20);
    assert(query.toSql() == `select "id", "users"."name" from "public"."users" where "email" = $1 and "age" >= $2 or "role" = $3 `
        ~ `and "deleted_at" is null order by "name" asc, "id" desc limit 10 offset 20`);
    assert(query.parameters() == ["ada@example.com", "18", "admin"]);
    assert(testQuery("t").whereIn("id", ["1", "2", "3"]).toSql() == `select * from "t" where "id" in ($1, $2, $3)`);
    assert(testQuery("t").whereIn("id", []).toSql() == `select * from "t" where false`);
}

// Writing.
unittest {
    auto query = testQuery("users").where("id", "7");
    auto update = query.updateSql(["name": "Ada", "email": null]);
    assert(update.sql == `update "users" set "email" = $1, "name" = $2 where "id" = $3`);
    assert(update.values.length == 3 && update.values[0] is null && update.values[1] == "Ada" && update.values[2] == "7");
    assert(query.deleteSql().sql == `delete from "users" where "id" = $1`);
    auto insert = testQuery("users").insertSql(["name": "Ada", "email": "a@b.co"]);
    assert(insert.sql == `insert into "users" ("email", "name") values ($1, $2) returning *` && insert.values == ["a@b.co", "Ada"]);
}

// Updating or deleting everything has to be said out loud.
unittest {
    foreach (action; [() => testQuery("users").deleteSql(), () => testQuery("users").updateSql(["a": "b"])]) {
        try {
            action();
            assert(0);
        } catch (Exception e) {
            assert(e.msg.indexOf("unrestricted") >= 0);
        }
    }
    assert(testQuery("users").unrestricted().deleteSql().sql == `delete from "users"`);
}

// Names and operators cannot carry SQL.
unittest {
    foreach (bad; [`users; drop table users`, `a"b`, `a b`, ``, `a..b`, `name) or (1=1`, `x'`]) {
        try {
            testQuery("t").where(bad, "1");
            assert(0, bad);
        } catch (Exception e) {
            assert(e.msg.indexOf("name") >= 0);
        }
    }
    try {
        testQuery("t").where("a", "= 1 or 1 =", "x");
        assert(0);
    } catch (Exception e) {
        assert(e.msg.indexOf("operator") >= 0);
    }
    // A value is never part of the SQL, whatever it holds.
    auto hostile = testQuery("t").where("name", "'; drop table t; --");
    assert(hostile.toSql().indexOf("drop") < 0 && hostile.parameters() == ["'; drop table t; --"]);
    assert(testQuery("t").where("name", "LIKE", "a%").toSql() == `select * from "t" where "name" like $1`);
}

// The builder against a real server. Set LARAVEL_D_TEST_DATABASE_URL to run it.
unittest {
    import std.stdio;
    auto url = getEnvironment("LARAVEL_D_TEST_DATABASE_URL");
    if (url.length == 0) {
        stderr.writeln("[query] Skipped: LARAVEL_D_TEST_DATABASE_URL is not set.");
        return;
    }
    auto db = new PostgresConnection(url);
    scope (exit) db.close();
    db.execute(`drop table if exists laravel_d_query`);
    db.execute(`create table laravel_d_query (id serial primary key, name text not null, age integer, note text)`);

    auto ada = db.table("laravel_d_query").insertGetId(["name": "Ada", "age": "36"]);
    db.table("laravel_d_query").insert(["name": "Grace", "age": "45", "note": null]);
    db.table("laravel_d_query").insert(["name": "Robert'); drop table laravel_d_query;--", "age": "9"]);
    assert(ada == "1" && db.table("laravel_d_query").count() == 3);

    auto adults = db.table("laravel_d_query").where("age", ">=", "18").orderBy("age", true).get();
    assert(adults.rows.length == 2 && adults.first("name") == "Grace");
    assert(adults.isNull(0, 3));                                    // `note` is NULL.
    assert(db.table("laravel_d_query").where("name", "Ada").value("age") == "36");
    assert(db.table("laravel_d_query").where("name", "nobody").value("age", "none") == "none");
    assert(db.table("laravel_d_query").whereNull("note").count() == 3 && db.table("laravel_d_query").whereNotNull("note").count() == 0);
    assert(db.table("laravel_d_query").whereIn("name", ["Ada", "Grace"]).count() == 2);
    assert(db.table("laravel_d_query").where("name", "ilike", "ada").exists() && !db.table("laravel_d_query").where("name", "Zed").exists());
    assert(db.table("laravel_d_query").where("name", "Robert'); drop table laravel_d_query;--").count() == 1);
    assert(db.table("laravel_d_query").orderBy("id").limit(1).offset(1).first().first("name") == "Grace");

    assert(db.table("laravel_d_query").where("name", "Ada").update(["age": "37", "note": "hello"]) == 1);
    assert(db.table("laravel_d_query").where("id", ada).value("age") == "37");
    assert(db.table("laravel_d_query").where("age", "<", "10").del() == 1);
    assert(db.table("laravel_d_query").count() == 2);
    assert(db.table("laravel_d_query").unrestricted().del() == 2);
    db.execute(`drop table laravel_d_query`);
}
