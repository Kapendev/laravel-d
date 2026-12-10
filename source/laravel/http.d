// ---
// Copyright 2026 The laravel-d authors
// SPDX-License-Identifier: MIT
// ---

/// Request and response types.
module laravel.http;

import std.json;
import laravel.internal;
import laravel.support;

alias Headers = string[string];

/// An incoming HTTP request. Header names are stored lower-cased.
final class Request {
    string method = "GET";
    string path = "/";
    string rawQuery;
    string[string] query;
    Headers headers;
    string[string] cookies;
    string[string] params;      /// route parameters
    string content;
    string remoteAddr;
    /// Per-request storage that middleware can use to pass data along.
    Object[string] attributes;

    /// Returns a header value. Names are case-insensitive.
    string header(string name, string fallback = "") const {
        if (auto p = name.toLowerAscii in headers) return *p;
        return fallback;
    }

    /// Returns a route parameter, such as `id` for `/users/{id}`.
    string param(string name, string fallback = "") const {
        if (auto p = name in params) return *p;
        return fallback;
    }

    /// Value from the route, query string, JSON body, or form body (in that order).
    string input(string name, string fallback = "") {
        if (auto p = name in params) return *p;
        if (auto p = name in query) return *p;
        auto form = bodyInput();
        if (auto p = name in form) return *p;
        return fallback;
    }

    /// Returns the body and the query string as one JSON object. Body values win over query values.
    /// Form and query values are strings. A JSON body keeps its types.
    JSONValue all() {
        JSONValue result = JSONValue(string[string].init);
        if (content.length != 0) {
            if (isJson()) {
                auto data = json();
                if (data.type == JSONType.object) result = data;
            } else {
                foreach (key, value; parseQuery(content)) result[key] = JSONValue(value);
            }
        }
        foreach (key, value; query) {
            if (!(key in result.object)) result[key] = JSONValue(value);
        }
        return result;
    }

    /// Returns true if the request body is JSON.
    bool isJson() const {
        return header("content-type").toLowerAscii.indexOf("json") >= 0;
    }

    /// Returns true if the client expects JSON: an `Accept` header with JSON or an `/api` path.
    bool wantsJson() const {
        return header("accept").toLowerAscii.indexOf("json") >= 0
            || path == "/api" || (path.length > 5 && path[0 .. 5] == "/api/");
    }

    /// Returns true if the request comes from the Inertia client.
    bool isInertia() const { return header("x-inertia").length > 0; }

    /// Parse the body as JSON. Throws HttpException(400) on malformed input.
    JSONValue json() {
        try return parseJSON(content);
        catch (JSONException)
            throw new HttpException(400, "Malformed JSON body.");
    }

    private string[string] bodyInput() {
        string[string] result;
        if (content.length == 0) return result;
        if (isJson()) {
            JSONValue v;
            try v = parseJSON(content); catch (JSONException) return result;
            if (v.type == JSONType.object)
                foreach (string k, val; v.object)
                    result[k] = val.type == JSONType.string ? val.str : val.toString;
            return result;
        }
        return parseQuery(content);
    }
}

/// An outgoing HTTP response with a small fluent API.
final class Response {
    int status = 200;
    Headers headers;
    string[] setCookies;
    string content;

    this(string content = "", int status = 200, string contentType = "text/html; charset=utf-8") {
        this.content = content;
        this.status = status;
        headers["Content-Type"] = contentType;
    }

    /// Sets a response header.
    Response header(string name, string value) {
        // Header names are case-insensitive, so replace an existing one instead of adding a twin.
        foreach (key; headers.keys) {
            if (key.toLowerAscii == name.toLowerAscii) headers.remove(key);
        }
        headers[name] = value;
        return this;
    }

    /// Sets the status code.
    Response withStatus(int s) { status = s; return this; }

    /// Queue a `Set-Cookie` header. Cookies are HttpOnly and SameSite=Lax by default.
    Response cookie(string name, string value, long maxAgeSeconds = 0,
                    bool httpOnly = true, string sameSite = "Lax", bool secure = false) {
        import std.conv;
        string c = name ~ "=" ~ urlEncode(value) ~ "; Path=/; SameSite=" ~ sameSite;
        if (maxAgeSeconds > 0) c ~= "; Max-Age=" ~ maxAgeSeconds.to!string;
        if (httpOnly) c ~= "; HttpOnly";
        if (secure) c ~= "; Secure";
        setCookies ~= c;
        return this;
    }

    /// Returns a response header value, or an empty string.
    string headerValue(string name) const {
        foreach (k, v; headers)
            if (k.toLowerAscii == name.toLowerAscii) return v;
        return "";
    }

    /// Creates an HTML response.
    static Response html(string content, int status = 200) {
        return new Response(content, status);
    }

    /// Creates a plain text response.
    static Response text(string content, int status = 200) {
        return new Response(content, status, "text/plain; charset=utf-8");
    }

    /// Creates a JSON response.
    static Response json(JSONValue value, int status = 200) {
        return new Response(value.toString, status, "application/json");
    }

    /// Creates a redirect response.
    static Response redirect(string location, int status = 302) {
        return new Response("", status).header("Location", location);
    }

    /// Creates an empty 204 response.
    static Response noContent() { return new Response("", 204); }
}

/// Throw from anywhere to short-circuit with an HTTP error.
class HttpException : Exception {
    int status;
    this(int status, string message = "", string file = __FILE__, size_t line = __LINE__) {
        super(message.length ? message : reasonPhrase(status), file, line);
        this.status = status;
    }
}

/// Throw `abort(404)` style, like Laravel's `abort()` helper.
noreturn abort(int status, string message = "") {
    throw new HttpException(status, message);
}

/// Returns the standard reason phrase of a status code.
string reasonPhrase(int status) {
    switch (status) {
    case 200: return "OK";
    case 201: return "Created";
    case 204: return "No Content";
    case 301: return "Moved Permanently";
    case 302: return "Found";
    case 303: return "See Other";
    case 304: return "Not Modified";
    case 400: return "Bad Request";
    case 401: return "Unauthorized";
    case 403: return "Forbidden";
    case 404: return "Not Found";
    case 405: return "Method Not Allowed";
    case 409: return "Conflict";
    case 413: return "Payload Too Large";
    case 431: return "Request Header Fields Too Large";
    case 501: return "Not Implemented";
    case 419: return "Page Expired";
    case 422: return "Unprocessable Entity";
    case 429: return "Too Many Requests";
    case 500: return "Server Error";
    case 503: return "Service Unavailable";
    default:
        import std.conv;
        return "Status " ~ status.to!string;
    }
}

/// Build a JSON object from alternating key/value arguments: `props("a", 1, "b", "x")`.
JSONValue props(A...)(A args) {
    static assert(A.length % 2 == 0, "props() needs key/value pairs");
    JSONValue obj = JSONValue(string[string].init);
    static foreach (i; 0 .. A.length / 2)
        obj[args[i * 2]] = toJson(args[i * 2 + 1]);
    return obj;
}

/// Convert common D values to JSON.
JSONValue toJson(T)(T value) {
    static if (is(T == JSONValue))
        return value;
    else static if (is(T == typeof(null)))
        return JSONValue(null);
    else static if (is(T == string) || is(T == const(char)[]))
        return JSONValue(cast(string) value);
    else
        return JSONValue(value);
}
