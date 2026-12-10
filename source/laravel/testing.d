// ---
// Copyright 2026 The laravel-d authors
// SPDX-License-Identifier: MIT
// ---

/// A test client that sends requests straight into the Application (no sockets).
module laravel.testing;

import std.conv;
import std.json;
import laravel.foundation;
import laravel.http;
import laravel.internal;
import laravel.support;

class AssertionFailure : Exception {
    this(string message, string file = __FILE__, size_t line = __LINE__) { super(message, file, line); }
}

private void check(bool ok, lazy string message, string file = __FILE__, size_t line = __LINE__) {
    if (!ok) throw new AssertionFailure(message, file, line);
}

final class TestResponse {
    Response response;
    this(Response r) { response = r; }

    int status() { return response.status; }
    string content() { return response.content; }
    JSONValue json() { return parseJSON(response.content); }

    /// Asserts the status code.
    TestResponse assertStatus(int expected) {
        check(response.status == expected, "Expected status " ~ expected.to!string ~ " but got "
              ~ response.status.to!string ~ ": " ~ response.content);
        return this;
    }
    /// Asserts a 200 status.
    TestResponse assertOk() { return assertStatus(200); }
    /// Asserts a 404 status.
    TestResponse assertNotFound() { return assertStatus(404); }
    /// Asserts a 403 status.
    TestResponse assertForbidden() { return assertStatus(403); }

    /// Asserts a redirect, optionally to a location.
    TestResponse assertRedirect(string location = "") {
        check(response.status >= 300 && response.status < 400, "Expected a redirect but got " ~ response.status.to!string);
        if (location.length)
            check(response.headerValue("Location") == location, "Expected redirect to " ~ location);
        return this;
    }

    /// Asserts the body contains the text.
    TestResponse assertSee(string text) {
        check(response.content.indexOf(text) >= 0, "Expected to see [" ~ text ~ "] in the response.");
        return this;
    }

    /// Asserts a response header.
    TestResponse assertHeader(string name, string value) {
        check(response.headerValue(name) == value, "Header " ~ name ~ " was [" ~ response.headerValue(name) ~ "]");
        return this;
    }

    /// Assert the whole JSON body equals `expected`.
    TestResponse assertJson(JSONValue expected) {
        auto actual = json();
        check(actual == expected, "JSON mismatch.\nExpected: " ~ expected.toString ~ "\nActual:   " ~ actual.toString);
        return this;
    }

    private JSONValue page() {
        if (response.headerValue("X-Inertia") == "true") return json();
        enum marker = `<script data-page="app" type="application/json">`;
        auto start = response.content.indexOf(marker);
        check(start >= 0, "The response is not an Inertia page.");
        auto rest = response.content[start + marker.length .. $];
        auto end = rest.indexOf("</script>");
        return parseJSON(rest[0 .. end]);
    }

    /// Assert the response renders the Inertia component `component`.
    TestResponse assertInertia(string component) {
        auto p = page();
        check(p["component"].str == component, "Expected component " ~ component ~ " but got " ~ p["component"].str);
        return this;
    }

    /// Asserts an Inertia prop.
    TestResponse assertProp(string key, JSONValue expected) {
        auto props = page()["props"];
        auto v = key in props.object;
        check(v !is null, "Prop [" ~ key ~ "] is missing.");
        check(*v == expected, "Prop [" ~ key ~ "] was " ~ v.toString ~ ", expected " ~ expected.toString);
        return this;
    }
    /// Asserts a string Inertia prop.
    TestResponse assertProp(string key, string expected) { return assertProp(key, JSONValue(expected)); }

    /// Asserts an Inertia prop is not in the response.
    TestResponse assertMissingProp(string key) {
        auto props = page()["props"];
        check((key in props.object) is null, "Prop [" ~ key ~ "] should not be in the response.");
        return this;
    }

    /// Asserts the page announces a deferred prop, which the client loads right after the page appears.
    TestResponse assertDeferred(string name, string group = "default") {
        auto announced = "deferredProps" in page().object;
        check(announced !is null, "The page has no deferred props.");
        auto names = group in announced.object;
        bool found;
        if (names !is null) {
            foreach (item; names.array) {
                if (item.str == name) found = true;
            }
        }
        check(found, "The prop [" ~ name ~ "] is not deferred in the group [" ~ group ~ "].");
        return this;
    }
}

/// Like a browser: keeps cookies and sends the CSRF token back automatically.
final class TestClient {
    Application app;
    string[string] cookies;
    string[string] defaultHeaders;

    this(Application app) { this.app = app; }

    /// Adds a header to every request.
    TestClient withHeader(string name, string value) {
        defaultHeaders[name.toLowerAscii] = value;
        return this;
    }

    /// Sends a GET request.
    TestResponse get(string uri, string[string] headers = null) { return send("GET", uri, "", headers); }
    /// Sends a GET request that accepts JSON.
    TestResponse getJson(string uri) { return get(uri, ["accept": "application/json"]); }

    /// Sends a JSON POST request.
    /// Sends an Inertia visit, like the client does when it follows a link.
    TestResponse visit(string uri) {
        return get(uri, ["x-inertia": "true"]);
    }

    /// Sends an Inertia partial reload of a page: only the props in `only` are asked for, and the ones in `except` are left out.
    TestResponse reload(string uri, string component, string[] only = null, string[] except = null) {
        string[string] headers = ["x-inertia": "true", "x-inertia-partial-component": component];
        if (only.length) headers["x-inertia-partial-data"] = only.joinBy(",");
        if (except.length) headers["x-inertia-partial-except"] = except.joinBy(",");
        return get(uri, headers);
    }

    TestResponse postJson(string uri, JSONValue content) {
        return send("POST", uri, content.toString, ["content-type": "application/json", "accept": "application/json"]);
    }

    /// Sends a form POST request.
    TestResponse post(string uri, string[string] form = null) {
        string[] parts;
        foreach (k, v; form) parts ~= urlEncode(k) ~ "=" ~ urlEncode(v);
        return send("POST", uri, parts.joinBy("&"), ["content-type": "application/x-www-form-urlencoded"]);
    }

    /// Sends any request.
    TestResponse send(string method, string uri, string content, string[string] headers) {
        auto req = new Request;
        req.method = method.toUpperAscii;
        auto q = uri.indexOf('?');
        req.path = q < 0 ? uri : uri[0 .. q];
        req.rawQuery = q < 0 ? "" : uri[q + 1 .. $];
        req.query = parseQuery(req.rawQuery);
        req.content = content;
        foreach (k, v; defaultHeaders) req.headers[k] = v;
        foreach (k, v; headers) req.headers[k.toLowerAscii] = v;
        req.cookies = cookies.dup;
        if (auto t = "XSRF-TOKEN" in cookies)
            if (("x-xsrf-token" in req.headers) is null) req.headers["x-xsrf-token"] = *t;

        auto res = app.handle(req);
        foreach (c; res.setCookies) {
            auto pair = c.splitBy(';')[0];
            auto eq = pair.indexOf('=');
            cookies[pair[0 .. eq]] = urlDecode(pair[eq + 1 .. $], false);
        }
        return new TestResponse(res);
    }
}

/// Build an application for tests: `.env` values are overridden with safe test settings.
Application createTestApplication(Options options, string[string] extraEnv = null) {
    string[string] env = ["APP_ENV": "testing", "APP_DEBUG": "true"];
    foreach (k, v; extraEnv) env[k] = v;
    foreach (k, v; options.envOverrides) env[k] = v;
    options.envOverrides = env;
    return new Application(options);
}
