// ---
// Copyright 2026 The laravel-d authors
// SPDX-License-Identifier: MIT
// ---

/// The `libpq` module provides access to PostgreSQL's client library.
/// These bindings match libpq 14 and newer. Only the commonly used functions are included.
/// Documentation: https://www.postgresql.org/docs/current/libpq.html
///
/// The library is loaded at run time with `loadLibpq` instead of being linked, so a program that does not use
/// PostgreSQL does not need libpq, and a missing library is an error message instead of a linker failure.
/// After `loadLibpq` returns true, the functions can be called like the C ones.
module laravel.bindings.libpq;

// --- Types

alias Oid = uint;

/// An opaque connection to a server.
struct PGconn;
/// An opaque result of a query.
struct PGresult;

alias ConnStatusType = int;
alias ExecStatusType = int;
alias PGTransactionStatusType = int;

enum : ConnStatusType {
    CONNECTION_OK  = 0,
    CONNECTION_BAD = 1,
}

enum : ExecStatusType {
    PGRES_EMPTY_QUERY    = 0,
    PGRES_COMMAND_OK     = 1,
    PGRES_TUPLES_OK      = 2,
    PGRES_COPY_OUT       = 3,
    PGRES_COPY_IN        = 4,
    PGRES_BAD_RESPONSE   = 5,
    PGRES_NONFATAL_ERROR = 6,
    PGRES_FATAL_ERROR    = 7,
    PGRES_COPY_BOTH      = 8,
    PGRES_SINGLE_TUPLE   = 9,
}

enum : PGTransactionStatusType {
    PQTRANS_IDLE    = 0,
    PQTRANS_ACTIVE  = 1,
    PQTRANS_INTRANS = 2,
    PQTRANS_INERROR = 3,
    PQTRANS_UNKNOWN = 4,
}

/// The field code of `PQresultErrorField` that holds the SQLSTATE error code.
enum int PG_DIAG_SQLSTATE = 'C';

// --- Functions

extern (C) @system nothrow @nogc {
    alias PQlibVersion_t = int function();
    alias PQconnectdb_t = PGconn* function(const(char)* conninfo);
    alias PQfinish_t = void function(PGconn* conn);
    alias PQstatus_t = ConnStatusType function(const(PGconn)* conn);
    alias PQerrorMessage_t = const(char)* function(const(PGconn)* conn);
    alias PQsetClientEncoding_t = int function(PGconn* conn, const(char)* encoding);
    alias PQserverVersion_t = int function(const(PGconn)* conn);
    alias PQtransactionStatus_t = PGTransactionStatusType function(const(PGconn)* conn);
    alias PQexec_t = PGresult* function(PGconn* conn, const(char)* command);
    alias PQexecParams_t = PGresult* function(PGconn* conn, const(char)* command, int nParams, const(Oid)* paramTypes,
        const(char*)* paramValues, const(int)* paramLengths, const(int)* paramFormats, int resultFormat);
    alias PQresultStatus_t = ExecStatusType function(const(PGresult)* res);
    alias PQresultErrorMessage_t = const(char)* function(const(PGresult)* res);
    alias PQresultErrorField_t = const(char)* function(const(PGresult)* res, int fieldcode);
    alias PQclear_t = void function(PGresult* res);
    alias PQntuples_t = int function(const(PGresult)* res);
    alias PQnfields_t = int function(const(PGresult)* res);
    alias PQfname_t = const(char)* function(const(PGresult)* res, int column_number);
    alias PQftype_t = Oid function(const(PGresult)* res, int column_number);
    alias PQgetvalue_t = const(char)* function(const(PGresult)* res, int row_number, int column_number);
    alias PQgetisnull_t = int function(const(PGresult)* res, int row_number, int column_number);
    alias PQgetlength_t = int function(const(PGresult)* res, int row_number, int column_number);
    alias PQcmdTuples_t = const(char)* function(PGresult* res);
    alias PQnoticeProcessor = void function(void* arg, const(char)* message);
    alias PQsetNoticeProcessor_t = PQnoticeProcessor function(PGconn* conn, PQnoticeProcessor proc, void* arg);
}

// These are filled in by `loadLibpq`. They are null until then.
__gshared {
    PQlibVersion_t PQlibVersion;
    PQconnectdb_t PQconnectdb;
    PQfinish_t PQfinish;
    PQstatus_t PQstatus;
    PQerrorMessage_t PQerrorMessage;
    PQsetClientEncoding_t PQsetClientEncoding;
    PQserverVersion_t PQserverVersion;
    PQtransactionStatus_t PQtransactionStatus;
    PQexec_t PQexec;
    PQexecParams_t PQexecParams;
    PQresultStatus_t PQresultStatus;
    PQresultErrorMessage_t PQresultErrorMessage;
    PQresultErrorField_t PQresultErrorField;
    PQclear_t PQclear;
    PQntuples_t PQntuples;
    PQnfields_t PQnfields;
    PQfname_t PQfname;
    PQftype_t PQftype;
    PQgetvalue_t PQgetvalue;
    PQgetisnull_t PQgetisnull;
    PQgetlength_t PQgetlength;
    PQcmdTuples_t PQcmdTuples;
    PQsetNoticeProcessor_t PQsetNoticeProcessor;
}

// --- Loading

private __gshared bool _isLoaded;
private __gshared string _loadError;

/// Returns true if `loadLibpq` found the library.
bool isLibpqLoaded() {
    return _isLoaded;
}

/// Returns why the last `loadLibpq` call failed, or an empty string.
string libpqLoadError() {
    return _loadError;
}

/// Loads libpq and fills in the functions. Returns false if the library or a function is missing.
/// An empty path tries the usual names for the platform. Call it once at startup, before other threads use libpq.
bool loadLibpq(string path = "") {
    if (_isLoaded) return true;
    _loadError = "";
    void* handle = null;
    string tried;
    foreach (name; path.length ? [path] : defaultLibpqNames) {
        handle = openLibrary(name);
        if (handle !is null) break;
        tried ~= (tried.length ? ", " : "") ~ name;
    }
    if (handle is null) {
        _loadError = "Could not find the PostgreSQL client library (libpq). Tried: " ~ tried
            ~ ". Install it (for example `apt install libpq5` or `dnf install libpq`) or pass its path.";
        return false;
    }

    string missing;
    void bind(T)(ref T target, const(char)* name) {
        auto symbol = findSymbol(handle, name);
        target = cast(T) symbol;
        if (symbol is null) {
            import core.stdc.string;
            missing ~= (missing.length ? ", " : "") ~ name[0 .. strlen(name)].idup;
        }
    }
    bind(PQlibVersion, "PQlibVersion");
    bind(PQconnectdb, "PQconnectdb");
    bind(PQfinish, "PQfinish");
    bind(PQstatus, "PQstatus");
    bind(PQerrorMessage, "PQerrorMessage");
    bind(PQsetClientEncoding, "PQsetClientEncoding");
    bind(PQserverVersion, "PQserverVersion");
    bind(PQtransactionStatus, "PQtransactionStatus");
    bind(PQexec, "PQexec");
    bind(PQexecParams, "PQexecParams");
    bind(PQresultStatus, "PQresultStatus");
    bind(PQresultErrorMessage, "PQresultErrorMessage");
    bind(PQresultErrorField, "PQresultErrorField");
    bind(PQclear, "PQclear");
    bind(PQntuples, "PQntuples");
    bind(PQnfields, "PQnfields");
    bind(PQfname, "PQfname");
    bind(PQftype, "PQftype");
    bind(PQgetvalue, "PQgetvalue");
    bind(PQgetisnull, "PQgetisnull");
    bind(PQgetlength, "PQgetlength");
    bind(PQcmdTuples, "PQcmdTuples");
    bind(PQsetNoticeProcessor, "PQsetNoticeProcessor");
    if (missing.length) {
        _loadError = "The PostgreSQL client library is too old or broken. Missing functions: " ~ missing;
        return false;
    }
    _isLoaded = true;
    return true;
}

private immutable defaultLibpqNames = () {
    version (Windows) {
        return ["libpq.dll"];
    } else version (OSX) {
        return ["libpq.5.dylib", "libpq.dylib", "/opt/homebrew/lib/libpq.dylib", "/usr/local/lib/libpq.dylib"];
    } else {
        return ["libpq.so.5", "libpq.so"];
    }
}();

version (Windows) {
    import core.sys.windows.winbase;

    private void* openLibrary(string name) {
        return LoadLibraryA((name ~ "\0").ptr);
    }

    private void* findSymbol(void* handle, const(char)* name) {
        return cast(void*) GetProcAddress(handle, name);
    }
} else {
    import core.sys.posix.dlfcn;

    private void* openLibrary(string name) {
        return dlopen((name ~ "\0").ptr, RTLD_NOW);
    }

    private void* findSymbol(void* handle, const(char)* name) {
        return dlsym(handle, name);
    }
}

// A missing library is an error message, not a crash.
unittest {
    if (isLibpqLoaded()) return;    // Another test already loaded it.
    assert(!loadLibpq("/nonexistent/libpq.so"));
    assert(!isLibpqLoaded());
    assert(libpqLoadError().length > 0);
}
