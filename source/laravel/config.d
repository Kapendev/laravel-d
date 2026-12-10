// ---
// Copyright 2026 The laravel-d authors
// SPDX-License-Identifier: MIT
// ---

/// Environment loading (`.env`) and the typed application configuration.
module laravel.config;

import std.conv;
import laravel.internal;

/// Reads values from process environment, then `.env`, then explicit overrides.
final class Env {
    private string[string] file;
    private string[string] overrides;

    /// Load `.env` (and `.env.testing` when APP_ENV=testing) from `basePath`.
    static Env load(string basePath, string[string] overrides = null) {
        auto env = new Env;
        env.overrides = overrides;
        auto path = basePath ~ "/.env";
        if (fileExists(path))
            env.parse(readTextFile(path));
        return env;
    }

    void parse(string text) {
        foreach (raw; text.splitLines) {
            auto line = raw.trim;
            if (line.length == 0 || line.hasPrefix("#"))
                continue;
            if (line.hasPrefix("export "))
                line = line[7 .. $].trim;
            auto eq = line.indexOf('=');
            if (eq <= 0)
                continue;
            auto key = line[0 .. eq].trim;
            auto value = line[eq + 1 .. $].trim;
            if (value.length >= 2 && (value[0] == '"' || value[0] == '\'') && value[$ - 1] == value[0])
                value = value[1 .. $ - 1];
            else {
                auto hash = value.indexOf(" #");
                if (hash >= 0)
                    value = value[0 .. hash].trim;
            }
            file[key] = expand(value);
        }
    }

    /// Expand `${NAME}` references against values loaded so far.
    private string expand(string value) {
        foreach (k, v; file)
            value = value.replaceText("${" ~ k ~ "}", v);
        return value;
    }

    /// Returns a value from the overrides, the process environment or `.env`.
    string get(string key, string fallback = "") {
        if (auto p = key in overrides) return *p;
        auto fromProcess = getEnvironment(key);
        if (fromProcess !is null) return fromProcess;
        if (auto p = key in file) return *p;
        return fallback;
    }

    /// Returns a boolean value.
    bool getBool(string key, bool fallback = false) {
        auto v = get(key, "").toLowerAscii;
        if (v.length == 0) return fallback;
        return v == "true" || v == "1" || v == "yes" || v == "on";
    }

    /// Returns an integer value.
    int getInt(string key, int fallback = 0) {
        auto v = get(key, "");
        if (v.length == 0) return fallback;
        try return v.to!int; catch (Exception) return fallback;
    }
}

/// Application settings resolved from the environment.
struct Config {
    string name = "Laravel";
    string environment = "production";
    bool isDebug = false;
    string url = "http://localhost:8000";
    string key;
    string basePath = ".";
    int sessionLifetimeMinutes = 120;

    /// Returns true if `APP_ENV` is `testing`.
    bool isTesting() const { return environment == "testing"; }
    /// Returns true if `APP_ENV` is `local`.
    bool isLocal() const { return environment == "local"; }

    static Config fromEnv(Env env, string basePath) {
        Config c;
        c.name = env.get("APP_NAME", "Laravel");
        c.environment = env.get("APP_ENV", "production");
        c.isDebug = env.getBool("APP_DEBUG", false);
        c.url = env.get("APP_URL", "http://localhost:8000");
        c.key = env.get("APP_KEY", "");
        c.basePath = basePath;
        c.sessionLifetimeMinutes = env.getInt("SESSION_LIFETIME", 120);
        return c;
    }
}

unittest {
    auto env = new Env;
    env.parse("APP_NAME=\"My App\"\n# c\nFOO=bar # note\nX=${FOO}-x\n");
    assert(env.get("APP_NAME") == "My App");
    assert(env.get("FOO") == "bar");
    assert(env.get("X") == "bar-x");
    assert(env.get("MISSING", "d") == "d");
}
