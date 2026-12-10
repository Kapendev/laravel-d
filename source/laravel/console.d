// ---
// Copyright 2026 The laravel-d authors
// SPDX-License-Identifier: MIT
// ---

/// Console commands and output helpers.
module laravel.console;

import laravel.internal;

/// Output and argument access for a running command.
final class Console {
    string[] arguments;                // positional arguments
    string[string] options;            // --name=value or --flag
    Object app;                        // the Application (cast when needed)
    private void delegate(string) sink;

    this(string[] args, void delegate(string) sink = null) {
        this.sink = sink;
        foreach (a; args) {
            if (a.hasPrefix("--")) {
                auto eq = a.indexOf('=');
                if (eq < 0) options[a[2 .. $]] = "true";
                else options[a[2 .. eq]] = a[eq + 1 .. $];
            } else arguments ~= a;
        }
    }

    /// Returns true if `--name` was passed.
    bool hasOption(string name) const { return (name in options) !is null; }
    /// Returns the value of `--name=value`.
    string option(string name, string fallback = "") const {
        if (auto p = name in options) return *p;
        return fallback;
    }

    /// Prints a line.
    void line(string text = "") {
        if (sink !is null) sink(text ~ "\n"); else printOut(text ~ "\n");
    }
    /// Prints an info line.
    void info(string text)  { line("  INFO  " ~ text); }
    /// Prints an error line.
    void error(string text) {
        if (sink !is null) sink("  ERROR  " ~ text ~ "\n"); else printError("  ERROR  " ~ text ~ "\n");
    }

    /// Print rows as an aligned table.
    void table(string[] headers, string[][] rows) {
        auto widths = new size_t[headers.length];
        foreach (i, h; headers) widths[i] = h.length;
        foreach (row; rows) foreach (i, cell; row) widths[i] = cell.length > widths[i] ? cell.length : widths[i];
        string fmt(string[] cells) {
            string[] parts;
            foreach (i, c; cells) parts ~= c ~ " ".repeatText(widths[i] - c.length);
            return parts.joinBy("  ");
        }
        line(fmt(headers));
        string[] rule;
        foreach (w; widths) rule ~= "-".repeatText(w);
        line(rule.joinBy("  "));
        foreach (row; rows) line(fmt(row));
    }
}

/// Base class for application commands. Return a process exit code from `run`.
abstract class Command {
    abstract string name();
    abstract string description();
    abstract int run(Console console);
}
