// ---
// Copyright 2026 The laravel-d authors
// SPDX-License-Identifier: MIT
// ---

/// Route registration, matching, groups and the middleware pipeline.
module laravel.routing;

import laravel.http;
import laravel.internal;
import laravel.support;

alias Handler = Response delegate(Request);
alias Next = Response delegate(Request);
alias Middleware = Response delegate(Request, Next);

/// Run `request` through `middleware` (outermost first), then `inner`.
Response runPipeline(Middleware[] middleware, Request request, Handler inner) {
    Response step(size_t i, Request r) {
        if (i == middleware.length)
            return inner(r);
        return middleware[i](r, (Request next) => step(i + 1, next));
    }
    return step(0, request);
}

final class Route {
    string method;
    string pattern;
    string routeName;
    Handler handler;
    Middleware[] middleware;
    private string[] segments;

    this(string method, string pattern, Handler handler, Middleware[] middleware) {
        this.method = method;
        this.pattern = normalize(pattern);
        this.handler = handler;
        this.middleware = middleware;
        this.segments = this.pattern == "/" ? [] : this.pattern[1 .. $].splitBy('/');
    }

    /// Give the route a name, usable with `Router.url`.
    Route named(string value) { routeName = value; return this; }

    /// Match `path` and fill `params`. `{id}` matches one segment.
    bool matches(string path, ref string[string] params) {
        auto parts = normalize(path) == "/" ? [] : normalize(path)[1 .. $].splitBy('/');
        if (parts.length != segments.length) return false;
        string[string] found;
        foreach (i, seg; segments) {
            if (seg.length > 2 && seg[0] == '{' && seg[$ - 1] == '}') {
                if (parts[i].length == 0) return false;
                found[seg[1 .. $ - 1]] = urlDecode(parts[i], false);
            } else if (seg != parts[i])
                return false;
        }
        foreach (k, v; found) params[k] = v;
        return true;
    }
}

/// Converts a function pointer or lambda to a middleware.
Middleware toMiddleware(F)(F value) {
    return delegateOf(value);
}

/// Converts a function pointer or lambda to a handler.
Handler toHandler(H)(H h) {
    return delegateOf(h);
}

/// Returns the path with a leading slash and without a trailing one.
string normalize(string path) {
    auto p = path.trim;
    if (p.length == 0) return "/";
    if (p[0] != '/') p = "/" ~ p;
    while (p.length > 1 && p[$ - 1] == '/') p = p[0 .. $ - 1];
    return p;
}

/// Collects routes. Groups share a path prefix and middleware.
final class Router {
    Route[] routes;
    Handler fallbackHandler;
    private string _prefix;
    private Middleware[] _groupMiddleware;

    /// Registers a GET route. The handler is a function, delegate or lambda of type `Response(Request)`.
    Route get(H)(string path, H h)    { return add("GET", path, toHandler(h)); }
    /// Registers a POST route.
    Route post(H)(string path, H h)   { return add("POST", path, toHandler(h)); }
    /// Registers a PUT route.
    Route put(H)(string path, H h)    { return add("PUT", path, toHandler(h)); }
    /// Registers a PATCH route.
    Route patch(H)(string path, H h)  { return add("PATCH", path, toHandler(h)); }
    /// Registers a DELETE route.
    Route del(H)(string path, H h){ return add("DELETE", path, toHandler(h)); }

    /// Registers a route for any method.
    Route add(string method, string path, Handler h) {
        auto r = new Route(method, _prefix ~ (path == "/" && _prefix.length ? "" : path),
                           h, _groupMiddleware.dup);
        routes ~= r;
        return r;
    }

    /// Register a handler for requests no route matched.
    void fallback(H)(H h) { fallbackHandler = toHandler(h); }

    /// Nest routes under a prefix with extra middleware.
    void group(string prefix, Middleware[] middleware, void delegate(Router) define) {
        auto oldPrefix = _prefix;
        auto oldMw = _groupMiddleware;
        _prefix = oldPrefix ~ prefix;
        _groupMiddleware = oldMw ~ middleware;
        scope (exit) { _prefix = oldPrefix; _groupMiddleware = oldMw; }
        define(this);
    }

    /// URL for a named route, substituting `{param}` placeholders.
    string url(string name, string[string] params = null) {
        foreach (r; routes)
            if (r.routeName == name) {
                auto u = r.pattern;
                foreach (k, v; params) u = u.replaceText("{" ~ k ~ "}", urlEncode(v));
                return u;
            }
        throw new Exception("Route [" ~ name ~ "] not defined.");
    }

    /// Resolve the route for a request. Sets `405` info when the path exists with another method.
    Route resolve(Request req, out bool methodNotAllowed) {
        methodNotAllowed = false;
        auto method = req.method.toUpperAscii;
        foreach (r; routes) {
            string[string] params;
            if (!r.matches(req.path, params)) continue;
            if (r.method == method || (method == "HEAD" && r.method == "GET")) {
                req.params = params;
                return r;
            }
            methodNotAllowed = true;
        }
        return null;
    }
}

unittest {
    auto router = new Router;
    router.get("/users/{id}", (Request r) => Response.text(r.param("id"))).named("users.show");
    router.group("/api", [], (Router api) {
        api.get("/version", (Request r) => Response.text("v"));
    });
    auto req = new Request; req.method = "GET"; req.path = "/users/42/";
    bool bad;
    auto route = router.resolve(req, bad);
    assert(route !is null && req.params["id"] == "42");
    assert(router.url("users.show", ["id": "7"]) == "/users/7");
    req.path = "/api/version";
    assert(router.resolve(req, bad) !is null);
    req.method = "POST"; req.path = "/users/1";
    assert(router.resolve(req, bad) is null && bad);
}
