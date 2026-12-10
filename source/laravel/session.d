// ---
// Copyright 2026 The laravel-d authors
// SPDX-License-Identifier: MIT
// ---

/// In-memory sessions with cookie transport, CSRF protection and a session auth guard.
module laravel.session;

import core.sync.mutex;
import core.time;
import laravel.http;
import laravel.routing;
import laravel.internal;
import laravel.support;

/// Per-visitor key/value storage. Access is not shared between requests of different visitors.
final class Session {
    string id;
    string[string] data;
    string[string] flashNow;       // flash data readable during this request
    string[string] flashNext;      // flash data for the next request
    MonoTime lastActivity;
    bool isNew;
    /// Held for the whole request, so parallel requests of one visitor run one after another.
    Mutex requestLock;

    this() {
        requestLock = new Mutex;
    }

    /// Returns a value, or the fallback.
    string get(string key, string fallback = "") {
        if (auto p = key in data) return *p;
        if (auto p = key in flashNow) return *p;
        return fallback;
    }

    /// Returns true if the key exists.
    bool has(string key) { return (key in data) !is null || (key in flashNow) !is null; }
    /// Stores a value.
    void put(string key, string value) { data[key] = value; }
    /// Removes a value.
    void forget(string key) { data.remove(key); }
    /// Stores a value that is only available during the next request.
    void flash(string key, string value) { flashNext[key] = value; }

    /// Session CSRF token, created on first use.
    string token() {
        if (auto p = "_token" in data) return *p;
        auto t = randomToken(32);
        data["_token"] = t;
        return t;
    }

    /// Replace the id and clear data (use after login/logout to prevent fixation).
    void regenerate(bool destroy = false) {
        if (destroy) data = null;
        id = randomToken(32);
    }
}

/// Thread-safe in-memory session store. Sessions do not survive a restart.
final class SessionStore {
    private Session[string] sessions;
    private Mutex lock;
    private long lifetimeSeconds;
    private MonoTime _lastPrune;
    private size_t _maxSessions;

    this(int lifetimeMinutes = 120, size_t maxSessions = 50_000) {
        _maxSessions = maxSessions;
        lock = new Mutex;
        lifetimeSeconds = lifetimeMinutes * 60L;
    }

    /// Returns the session with the given id, or a new one.
    Session start(string id) {
        lock.lock();
        scope (exit) lock.unlock();
        auto now = MonoTime.currTime;
        // Pruning scans every session, so it only runs about once a minute.
        if ((now - _lastPrune).total!"seconds" >= 60) {
            prune(now);
            _lastPrune = now;
        }
        if (id.length > 0)
            if (auto p = id in sessions) {
                auto s = *p;
                s.flashNow = s.flashNext;
                s.flashNext = null;
                s.lastActivity = now;
                s.isNew = false;
                return s;
            }
        if (sessions.length >= _maxSessions) evictOldest();
        auto s = new Session;
        s.id = randomToken(32);
        s.lastActivity = now;
        s.isNew = true;
        sessions[s.id] = s;
        return s;
    }

    /// Persist a session, moving it if its id was regenerated.
    void save(string oldId, Session s) {
        lock.lock();
        scope (exit) lock.unlock();
        if (oldId != s.id) sessions.remove(oldId);
        sessions[s.id] = s;
    }

    /// Makes room when too many visitors (or bots) created sessions.
    private void evictOldest() {
        string oldest;
        MonoTime oldestTime = MonoTime.max;
        foreach (k, s; sessions) {
            if (s.lastActivity < oldestTime) {
                oldest = k;
                oldestTime = s.lastActivity;
            }
        }
        if (oldest.length) sessions.remove(oldest);
    }

    /// Returns the number of stored sessions.
    size_t count() {
        lock.lock();
        scope (exit) lock.unlock();
        return sessions.length;
    }

    private void prune(MonoTime now) {
        string[] dead;
        foreach (k, s; sessions)
            if ((now - s.lastActivity).total!"seconds" > lifetimeSeconds) dead ~= k;
        foreach (k; dead) sessions.remove(k);
    }
}

enum sessionCookieName = "laravel_session";

/// Returns the session of a request. Needs the session middleware, which web routes include.
Session sessionOf(Request r) {
    if (auto p = "session" in r.attributes) return cast(Session) *p;
    return null;
}

/// Starts the session before the handler and writes the cookie afterwards.
Middleware startSession(SessionStore store, bool secureCookie = false) {
    return (Request req, Next next) {
        auto session = store.start(req.cookies.get(sessionCookieName, ""));
        session.requestLock.lock();
        scope (exit) session.requestLock.unlock();
        auto originalId = session.id;
        req.attributes["session"] = session;
        auto res = next(req);
        store.save(originalId, session);
        res.cookie(sessionCookieName, session.id, 0, true, "Lax", secureCookie);
        return res;
    };
}

/// Verifies the CSRF token on state-changing requests and sets the `XSRF-TOKEN` cookie
/// that Inertia and axios echo back in `X-XSRF-TOKEN`.
Middleware verifyCsrfToken(string[] except = []) {
    return (Request req, Next next) {
        auto session = sessionOf(req);
        auto m = req.method.toUpperAscii;
        bool reading = m == "GET" || m == "HEAD" || m == "OPTIONS";
        if (session !is null && !reading && !isExcepted(req.path, except)) {
            auto sent = req.header("x-csrf-token", req.header("x-xsrf-token", req.input("_token")));
            if (sent.length == 0 || !constantTimeEquals(sent, session.token()))
                throw new HttpException(419, "Page Expired");
        }
        auto res = next(req);
        if (session !is null)
            res.cookie("XSRF-TOKEN", session.token(), 0, false);
        return res;
    };
}

private bool isExcepted(string path, string[] except) {
    foreach (p; except) {
        if (p.length && p[$ - 1] == '*' ? path.hasPrefix(p[0 .. $ - 1]) : path == p)
            return true;
    }
    return false;
}

/// Cross-origin settings for API routes.
struct CorsConfig {
    string[] paths = ["api/*"];
    string[] origins = ["*"];
    string[] methods = ["*"];
    string[] headers = ["*"];
    bool credentials = false;
    int maxAge = 0;
}

/// Adds CORS headers to the matching paths and answers preflight requests.
Middleware handleCors(CorsConfig cfg) {
        return (Request req, Next next) {
        bool applies;
        foreach (p; cfg.paths) {
            auto pp = p.hasPrefix("/") ? p : "/" ~ p;
            if (pp[$ - 1] == '*' ? req.path.hasPrefix(pp[0 .. $ - 1]) : req.path == pp) applies = true;
        }
        auto origin = req.header("origin");
        if (!applies || origin.length == 0) return next(req);

        bool any = cfg.origins.contains("*");
        if (!any && !cfg.origins.contains(origin)) return next(req);

        Response res;
        if (req.method.toUpperAscii == "OPTIONS" && req.header("access-control-request-method").length) {
            res = Response.noContent();
            import std.conv;
            res.header("Access-Control-Allow-Methods",
                cfg.methods.contains("*") ? "GET, POST, PUT, PATCH, DELETE, OPTIONS" : cfg.methods.joinBy(", "));
            res.header("Access-Control-Allow-Headers",
                cfg.headers.contains("*") ? req.header("access-control-request-headers", "*") : cfg.headers.joinBy(", "));
            res.header("Access-Control-Max-Age", cfg.maxAge.to!string);
        } else
            res = next(req);
        // With credentials a wildcard is invalid, so echo the origin instead.
        res.header("Access-Control-Allow-Origin", (any && !cfg.credentials) ? "*" : origin);
        if (cfg.credentials) res.header("Access-Control-Allow-Credentials", "true");
        if (!(any && !cfg.credentials)) {
            auto vary = res.headerValue("Vary");
            res.header("Vary", vary.length ? vary ~ ", Origin" : "Origin");
        }
        return res;
    };
}

/// Session-based authentication. `resolve` maps a stored identifier to a user object.
final class Auth {
    enum sessionKey = "login_id";

    /// Logs a user in by storing the identifier in the session.
    static void login(Request r, string identifier) {
        auto s = sessionOf(r);
        s.regenerate();
        s.put(sessionKey, identifier);
    }

    /// Logs the user out and clears the session.
    static void logout(Request r) {
        sessionOf(r).regenerate(true);
    }

    /// Returns true if a user is logged in.
    static bool check(Request r) {
        auto s = sessionOf(r);
        return s !is null && s.has(sessionKey);
    }

    /// Returns the identifier of the logged in user, or an empty string.
    static string id(Request r) {
        auto s = sessionOf(r);
        return s is null ? "" : s.get(sessionKey);
    }
}

/// Reject unauthenticated requests: 401 for JSON clients, redirect to `loginPath` otherwise.
Middleware requireAuth(string loginPath = "/login") {
    return (Request req, Next next) {
        if (Auth.check(req)) return next(req);
        if (req.wantsJson()) throw new HttpException(401, "Unauthenticated.");
        return Response.redirect(loginPath);
    };
}

unittest {
    auto store = new SessionStore;
    auto s = store.start("");
    assert(s.isNew);
    s.put("a", "1");
    s.flash("status", "ok");
    store.save(s.id, s);
    auto s2 = store.start(s.id);
    assert(!s2.isNew && s2.get("a") == "1" && s2.get("status") == "ok");
    auto s3 = store.start(s.id);
    assert(s3.get("status") == "");
}

// The store keeps its size bounded.
unittest {
    auto store = new SessionStore(120, 3);
    foreach (_; 0 .. 10) {
        auto s = store.start("");
        store.save(s.id, s);
    }
    assert(store.count <= 3);
}
