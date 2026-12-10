// ---
// Copyright 2026 The laravel-d authors
// SPDX-License-Identifier: MIT
// ---

/// Inertia v3 server adapter plus Vite asset tags.
module laravel.inertia;

import std.json;
import laravel.http;
import laravel.routing;
import laravel.session;
import laravel.internal;
import laravel.support;

/// Settings for the Inertia middleware. Set `share` to provide props for every page.
struct InertiaOptions {
    JSONValue delegate(Request) share;
    string errorPage;                 /// component used to render HTTP errors, e.g. "Error"
    string rootView = "resources/views/app.html";
    string rootId = "app";
    string assetVersion;                  /// asset version; a mismatch makes the client reload
    string basePath = ".";
}

private __gshared InertiaOptions current;

/// Middleware that shares props, validates asset versions and converts redirects for Inertia.
Middleware inertiaMiddleware(InertiaOptions options) {
    // Without an explicit version, use a hash of the Vite manifest so a new build reloads open pages.
    if (options.assetVersion.length == 0) {
        foreach (candidate; ["/public/build/manifest.json", "/public/build/.vite/manifest.json"]) {
            if (fileExists(options.basePath ~ candidate)) {
                import std.digest.md;
                options.assetVersion = md5Of(readTextFile(options.basePath ~ candidate)).toHexString.idup;
                break;
            }
        }
    }
    current = options;
    return (Request req, Next next) {
        if (req.isInertia && req.method == "GET"
            && options.assetVersion.length && req.header("x-inertia-version") != options.assetVersion) {
            auto r = new Response("", 409);
            r.header("X-Inertia-Location", req.path);
            return r;
        }
        auto res = next(req);
        if (req.isInertia) {
            res.header("Vary", "X-Inertia");
            // A 302 after PUT/PATCH/DELETE must become a 303 so the browser re-issues a GET.
            if (res.status == 302 && (req.method == "PUT" || req.method == "PATCH" || req.method == "DELETE"))
                res.status = 303;
        }
        return res;
    };
}

// --- Lazy Props

/// When a lazy prop is computed. See `optional`, `always` and `deferred`.
enum LazyKind : ubyte {
    optional,
    always,
    deferred,
}

/// A prop that is only computed when it is needed. Make one with `optional`, `always` or `deferred`.
struct LazyProp {
    string name;
    JSONValue delegate() resolve;
    LazyKind kind;
    string group = "default";
}

/// A prop that is left out unless a partial reload asks for it by name, for example `router.reload({ only: ['users'] })`.
/// The function only runs when the prop is sent. Use it for data that is expensive or rarely needed.
LazyProp optional(F)(string name, F resolve) {
    return LazyProp(name, delegateOf(resolve), LazyKind.optional);
}

/// A prop that is sent on every response, even when a partial reload does not ask for it.
LazyProp always(F)(string name, F resolve) {
    return LazyProp(name, delegateOf(resolve), LazyKind.always);
}

/// A prop that is left out of the first response, and loaded by the client right after the page appears.
/// The page announces it in `deferredProps`. Props of the same group are loaded together.
LazyProp deferred(F)(string name, F resolve, string group = "default") {
    return LazyProp(name, delegateOf(resolve), LazyKind.deferred, group);
}

/// Which props a request wants. A partial reload only applies to the page it was made on.
private struct PartialFilter {
    bool isPartial;
    string[] only;
    string[] except;

    /// Returns true if the request asked for any props by name.
    bool hasNames() const {
        return only.length > 0 || except.length > 0;
    }

    /// Returns true if `only` and `except` leave the prop in.
    bool selects(string name) const {
        auto isOnly = only.length == 0;
        foreach (candidate; only) {
            if (candidate == name) isOnly = true;
        }
        foreach (candidate; except) {
            if (candidate == name) return false;
        }
        return isOnly;
    }
}

private PartialFilter partialFilter(Request req, string component) {
    PartialFilter filter;
    if (!req.isInertia || req.header("x-inertia-partial-component") != component) return filter;
    filter.isPartial = true;
    foreach (name; req.header("x-inertia-partial-data").splitBy(',')) {
        // A dotted path such as `auth.user` selects the whole `auth` prop. Nested paths are not cut apart.
        auto top = name.trim.splitBy('.')[0];
        if (top.length) filter.only ~= top;
    }
    foreach (name; req.header("x-inertia-partial-except").splitBy(',')) {
        auto trimmed = name.trim;
        if (trimmed.length && trimmed.indexOf('.') < 0) filter.except ~= trimmed;
    }
    return filter;
}

/// Renders an Inertia page. The reply is JSON for Inertia visits and the root view for the first visit.
///
/// `pageProps` are regular props: they are sent on full visits, and on partial reloads that ask for them.
/// `lazyProps` are computed only when needed, see `optional`, `always` and `deferred`.
/// The `errors` prop is always sent.
Response render(Request req, string component, JSONValue pageProps = JSONValue(string[string].init), LazyProp[] lazyProps = null) {
    auto options = current;
    auto filter = partialFilter(req, component);

    JSONValue regular = JSONValue(string[string].init);
    if (options.share !is null) {
        auto shared_ = options.share(req);
        if (shared_.type == JSONType.object) {
            foreach (string k, v; shared_.object) regular[k] = v;
        }
    }
    if (pageProps.type == JSONType.object) {
        foreach (string k, v; pageProps.object) regular[k] = v;
    }

    JSONValue included = JSONValue(string[string].init);
    foreach (string k, v; regular.object) {
        if (!filter.isPartial || filter.selects(k)) included[k] = v;
    }

    // Validation errors are flashed into the session by the redirect that sent the visitor back.
    included["errors"] = JSONValue(string[string].init);
    auto session = sessionOf(req);
    if (session !is null && session.has("errors")) {
        try included["errors"] = parseJSON(session.get("errors"));
        catch (JSONException) {}
    } else if (auto sent = "errors" in regular.object) {
        included["errors"] = *sent;
    }

    string[] groupOrder;
    string[][string] deferredGroups;
    foreach (lazy_; lazyProps) {
        final switch (lazy_.kind) {
            case LazyKind.always:
                included[lazy_.name] = lazy_.resolve();
                break;
            case LazyKind.optional:
                if (filter.isPartial && filter.hasNames && filter.selects(lazy_.name)) included[lazy_.name] = lazy_.resolve();
                break;
            case LazyKind.deferred:
                if (filter.isPartial) {
                    if (filter.hasNames && filter.selects(lazy_.name)) included[lazy_.name] = lazy_.resolve();
                } else {
                    if (!(lazy_.group in deferredGroups)) groupOrder ~= lazy_.group;
                    deferredGroups[lazy_.group] ~= lazy_.name;
                }
                break;
        }
    }

    auto page = JSONValue([
        "component": JSONValue(component),
        "props": included,
        "url": JSONValue(req.path ~ (req.rawQuery.length ? "?" ~ req.rawQuery : "")),
        "version": JSONValue(options.assetVersion),
    ]);
    if (groupOrder.length) {
        auto groups = JSONValue(string[string].init);
        foreach (group; groupOrder) {
            JSONValue[] names;
            foreach (name; deferredGroups[group]) names ~= JSONValue(name);
            groups[group] = JSONValue(names);
        }
        page["deferredProps"] = groups;
    }

    if (req.isInertia) {
        auto r = Response.json(page);
        r.header("X-Inertia", "true");
        r.header("Vary", "X-Inertia");
        return r;
    }
    return Response.html(renderRoot(options, component, page));
}

/// Render the HTTP error page for `status` (used by the exception handler).
Response renderError(Request req, int status, string message) {
    return render(req, current.errorPage,
        props("error", props("status", status, "message", message))).withStatus(status);
}

bool hasErrorPage() { return current.errorPage.length > 0; }

private string renderRoot(InertiaOptions o, string component, JSONValue page) {
    auto path = o.basePath ~ "/" ~ o.rootView;
    string tpl = fileExists(path) ? readTextFile(path) : defaultView;
    auto json = scriptSafeJson(page.toString);
    auto content = `<script data-page="` ~ escapeHtml(o.rootId) ~ `" type="application/json">`
               ~ json ~ `</script><div id="` ~ escapeHtml(o.rootId) ~ `"></div>`;
    auto entries = ["resources/js/app.tsx", "resources/js/pages/" ~ component ~ ".tsx"];
    return tpl
        .replaceText("{{ vite_react_refresh() }}", viteReactRefresh(o.basePath))
        .replaceText(`{{ vite("resources/js/app.tsx", "resources/js/pages/" ~ page.component ~ ".tsx") }}`,
                 viteTags(o.basePath, entries))
        .replaceText("{{ inertia_head }}", "")
        .replaceText("{{ inertia }}", content);
}

/// JSON that is safe inside a `<script>` element: `<`, `>`, `&` and line separators escaped.
string scriptSafeJson(string json) {
    return json.replaceText("<", "\\u003c").replaceText(">", "\\u003e").replaceText("&", "\\u0026")
               .replaceText("\u2028", "\\u2028").replaceText("\u2029", "\\u2029");
}

private enum defaultView = `<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
{{ vite_react_refresh() }}
{{ vite("resources/js/app.tsx", "resources/js/pages/" ~ page.component ~ ".tsx") }}
</head><body>{{ inertia }}</body></html>`;

// --- Vite

private string hotUrl(string basePath) {
    auto hot = basePath ~ "/public/hot";
    return fileExists(hot) ? readTextFile(hot).trim : "";
}

string viteReactRefresh(string basePath) {
    auto hot = hotUrl(basePath);
    if (hot.length == 0) return "";
    return `<script type="module">import RefreshRuntime from '` ~ escapeHtml(hot) ~ `/@react-refresh';
RefreshRuntime.injectIntoGlobalHook(window);window.$RefreshReg$ = () => {};
window.$RefreshSig$ = () => (type) => type;window.__vite_plugin_react_preamble_installed__ = true;</script>`;
}

/// Script/link tags for `entries`: the dev server when `public/hot` exists, else the build manifest.
string viteTags(string basePath, string[] entries) {
    auto hot = hotUrl(basePath);
    string o;
    if (hot.length) {
        o ~= `<script type="module" src="` ~ escapeHtml(hot) ~ `/@vite/client"></script>`;
        foreach (e; entries)
            o ~= `<script type="module" src="` ~ escapeHtml(hot ~ "/" ~ e) ~ `"></script>`;
        return o;
    }
    string manifestPath;
    foreach (c; ["/public/build/.vite/manifest.json", "/public/build/manifest.json"])
        if (fileExists(basePath ~ c)) { manifestPath = basePath ~ c; break; }
    if (manifestPath.length == 0) return "";

    JSONValue manifest;
    try manifest = parseJSON(readTextFile(manifestPath)); catch (JSONException) return "";
    bool[string] seen;
    bool[string] emitted;
    void add(string tag) {
        if (tag in emitted) return;
        emitted[tag] = true;
        o ~= tag;
    }
    foreach (e; entries ~ ["resources/css/app.css"]) {
        auto chunk = e in manifest.object;
        if (chunk is null) continue;
        void emit(string key) {
            if (key in seen) return;
            seen[key] = true;
            auto c = key in manifest.object;
            if (c is null) return;
            if (auto imps = "imports" in c.object)
                foreach (i; imps.array) emit(i.str);
            if (auto css = "css" in c.object)
                foreach (f; css.array)
                    add(`<link rel="stylesheet" href="/build/` ~ escapeHtml(f.str) ~ `">`);
            if (auto f = "file" in c.object) {
                auto file = f.str;
                if (file.length > 4 && file[$ - 4 .. $] == ".css")
                    add(`<link rel="stylesheet" href="/build/` ~ escapeHtml(file) ~ `">`);
                else if (key == e)
                    add(`<script type="module" src="/build/` ~ escapeHtml(file) ~ `"></script>`);
                else
                    add(`<link rel="modulepreload" href="/build/` ~ escapeHtml(file) ~ `">`);
            }
        }
        emit(e);
    }
    return o;
}

unittest {
    assert(scriptSafeJson(`{"a":"</script>"}`) == `{"a":"\u003c/script\u003e"}`);
}

// Validation errors flashed into the session become the `errors` prop of the next page.
unittest {
    auto store = new SessionStore;
    auto first = store.start("");
    first.flash("errors", `{"email":"The email field is required."}`);
    store.save(first.id, first);

    auto request = new Request;
    request.path = "/form";
    request.headers["x-inertia"] = "true";
    request.attributes["session"] = store.start(first.id);
    auto page = parseJSON(render(request, "Form", props("title", "Sign up")).content);
    assert(page["component"].str == "Form" && page["props"]["title"].str == "Sign up");
    assert(page["props"]["errors"]["email"].str == "The email field is required.");

    // Without errors the prop is an empty object.
    auto clean = new Request;
    clean.headers["x-inertia"] = "true";
    assert(parseJSON(render(clean, "Form").content)["props"]["errors"].object.length == 0);
}

// --- Tests

/// A page with every kind of prop, and a counter that shows which functions ran.
private Response lazyPage(Request request, ref int computed) {
    int* counter = &computed;
    return render(request, "Users/Index", props("filters", "all", "title", "People"), [
        optional("permissions", { *counter += 1; return JSONValue("admin"); }),
        optional("users", { *counter += 1; return JSONValue(["Ada", "Grace"]); }),
        always("flash", { *counter += 1; return JSONValue("saved"); }),
        deferred("stats", { *counter += 1; return JSONValue(42); }),
        deferred("chart", { *counter += 1; return JSONValue("png"); }, "charts"),
    ]);
}

private Request inertiaRequest(string[string] headers = null) {
    auto request = new Request;
    request.path = "/users";
    request.headers["x-inertia"] = "true";
    foreach (name, value; headers) request.headers[name] = value;
    return request;
}

private JSONValue pageOf(Response response) {
    return parseJSON(response.content);
}

// A full visit: regular and always props are sent, optional ones are not, deferred ones are announced.
unittest {
    int computed;
    auto page = pageOf(lazyPage(inertiaRequest(), computed));
    auto props = page["props"].object;
    assert("filters" in props && "title" in props && "flash" in props && "errors" in props);
    assert(("permissions" in props) is null && ("users" in props) is null && ("stats" in props) is null && ("chart" in props) is null);
    assert(page["deferredProps"]["default"].array[0].str == "stats" && page["deferredProps"]["charts"].array[0].str == "chart");
    assert(computed == 1);          // Only `always` ran.
}

// A partial reload of the same page: `only` picks props, always props stay, and nothing else is computed.
unittest {
    int computed;
    auto request = inertiaRequest(["x-inertia-partial-component": "Users/Index", "x-inertia-partial-data": "users, stats"]);
    auto page = pageOf(lazyPage(request, computed));
    auto props = page["props"].object;
    assert(props["users"].array.length == 2 && props["stats"].integer == 42 && props["flash"].str == "saved" && "errors" in props);
    assert(("filters" in props) is null && ("title" in props) is null && ("permissions" in props) is null && ("chart" in props) is null);
    assert(("deferredProps" in page.object) is null);       // Deferred props are only announced on full visits.
    assert(computed == 3);          // `users`, `stats` and `flash`. Not `permissions` or `chart`.
}

// `except` alone returns everything else, and always props ignore it.
unittest {
    int computed;
    auto request = inertiaRequest(["x-inertia-partial-component": "Users/Index", "x-inertia-partial-except": "title,flash"]);
    auto props = pageOf(lazyPage(request, computed))["props"].object;
    assert("filters" in props && ("title" in props) is null && props["flash"].str == "saved");
    // Optional props are picked by `except` too, since it does not leave them out.
    assert("users" in props && "permissions" in props);
}

// `only` and `except` together: only first, then except.
unittest {
    int computed;
    auto request = inertiaRequest(["x-inertia-partial-component": "Users/Index", "x-inertia-partial-data": "title,filters", "x-inertia-partial-except": "title"]);
    auto props = pageOf(lazyPage(request, computed))["props"].object;
    assert("filters" in props && ("title" in props) is null);
}

// A reload of another page is a full visit, and dotted paths pick the top-level prop.
unittest {
    int computed;
    auto other = inertiaRequest(["x-inertia-partial-component": "Other/Page", "x-inertia-partial-data": "users"]);
    auto page = pageOf(lazyPage(other, computed));
    assert(("users" in page["props"].object) is null && "filters" in page["props"].object && "deferredProps" in page.object);

    int again;
    auto dotted = inertiaRequest(["x-inertia-partial-component": "Users/Index", "x-inertia-partial-data": "filters.name"]);
    auto props = pageOf(lazyPage(dotted, again))["props"].object;
    assert("filters" in props && ("title" in props) is null);
}

// A partial header without names (a plain reload) sends the regular props and still skips the optional ones.
unittest {
    int computed;
    auto request = inertiaRequest(["x-inertia-partial-component": "Users/Index"]);
    auto page = pageOf(lazyPage(request, computed));
    auto props = page["props"].object;
    assert("filters" in props && ("users" in props) is null && ("stats" in props) is null && computed == 1);
}

// The first visit of a browser has the props in the page, and the deferred ones announced.
unittest {
    auto request = new Request;
    request.path = "/users";
    auto html = render(request, "Users/Index", props("title", "People"), [deferred("stats", { return JSONValue(1); })]).content;
    assert(html.indexOf(`"deferredProps":{"default":["stats"]}`) >= 0 && html.indexOf(`"title":"People"`) >= 0);
}
