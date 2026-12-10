// ---
// Copyright 2026 The laravel-d authors
// SPDX-License-Identifier: MIT
// ---

/// Code generators behind the `make:*` commands.
module laravel.generators;

import std.ascii;
import laravel.internal;

/// A file that a generator wants to create.
struct GeneratedFile {
    string path;    /// Relative to the project folder.
    string content;
    string hint;    /// What to do next, such as where to register the file.
}

/// Returns true if the name only has letters, digits and underscores, and does not start with a digit.
bool isValidName(string name) {
    if (name.length == 0 || (name[0] >= '0' && name[0] <= '9')) return false;
    foreach (c; name) {
        if (!isAlphaNum(c) && c != '_') return false;
    }
    return true;
}

/// Converts `SendReport` or `send_report` to `send_report`.
string toSnake(string name) {
    string result;
    foreach (i, c; name) {
        if (isUpper(c)) {
            if (i != 0 && name[i - 1] != '_') result ~= '_';
            result ~= toLower(c);
        } else {
            result ~= c;
        }
    }
    return result;
}

/// Converts `send_report` or `SendReport` to `SendReport`.
string toPascal(string name) {
    string result;
    auto isStart = true;
    foreach (c; name) {
        if (c == '_') {
            isStart = true;
        } else {
            result ~= isStart ? toUpper(c) : c;
            isStart = false;
        }
    }
    return result;
}

/// Describes a handler module with the usual resource actions.
GeneratedFile makeHandler(string name) {
    auto snake = toSnake(name);
    auto content = q{module app.handlers.%s;

import laravel;

/// Lists the resources.
Response index(Request request) {
    return Response.text("%s.index");
}

/// Shows one resource.
Response show(Request request) {
    return Response.text("%s " ~ request.param("id"));
}

/// Stores a new resource. A failed rule answers with 422 (JSON) or sends the visitor back with the errors.
Response store(Request request) {
    auto data = request.validate(["name": "required|string|max:255"]);
    return Response.text("%s.store " ~ data.get("name"), 201);
}

/// Updates a resource.
Response update(Request request) {
    auto data = request.validate(["name": "required|string|max:255"]);
    return Response.text("%s.update " ~ request.param("id") ~ " " ~ data.get("name"));
}

/// Deletes a resource.
Response destroy(Request request) {
    return Response.noContent();
}
}.replaceText("%s", snake);
    auto hint = "Register it in source/app/routes/web.d:\n"
        ~ "  import " ~ snake ~ " = app.handlers." ~ snake ~ ";\n"
        ~ "  route.get(\"/" ~ snake ~ "\", &" ~ snake ~ ".index);\n"
        ~ "  route.get(\"/" ~ snake ~ "/{id}\", &" ~ snake ~ ".show);";
    return GeneratedFile("source/app/handlers/" ~ snake ~ ".d", content, hint);
}

/// Describes a console command class.
GeneratedFile makeCommand(string name) {
    auto snake = toSnake(name);
    auto pascal = toPascal(name);
    auto commandName = snake.replaceText("_", "-");
    auto content = q{module app.commands.%snake;

import laravel;

/// Describe what the command does.
final class %pascal : Command {
    override string name() { return "%command"; }
    override string description() { return "Describe what the command does"; }
    override int run(Console console) {
        console.line("%command ran.");
        return 0;
    }
}
}.replaceText("%snake", snake).replaceText("%pascal", pascal).replaceText("%command", commandName);
    auto hint = "Register it in source/app/commands/all.d:\n"
        ~ "  import app.commands." ~ snake ~ " : " ~ pascal ~ ";\n"
        ~ "  Command[] commands() { return [new Inspire, new " ~ pascal ~ "]; }";
    return GeneratedFile("source/app/commands/" ~ snake ~ ".d", content, hint);
}

/// Describes an event class.
GeneratedFile makeEvent(string name) {
    auto snake = toSnake(name);
    auto pascal = toPascal(name);
    auto content = q{module app.events.%snake;

/// Describe what happened.
final class %pascal {
    ulong id;

    this(ulong id) {
        this.id = id;
    }
}
}.replaceText("%snake", snake).replaceText("%pascal", pascal);
    auto hint = "Listen to it in source/app/listeners/all.d:\n"
        ~ "  events.listen!" ~ pascal ~ "((" ~ pascal ~ " event) { /* ... */ });";
    return GeneratedFile("source/app/events/" ~ snake ~ ".d", content, hint);
}

/// Writes a generated file below `basePath`. Returns false if it exists and `isForced` is false.
bool writeGenerated(string basePath, GeneratedFile file, bool isForced = false) {
    auto target = basePath ~ "/" ~ file.path;
    if (fileExists(target) && !isForced) return false;
    makeDirectories(folderOf(target));
    writeFile(target, file.content);
    return true;
}

unittest {
    assert(isValidName("SendReport") && isValidName("posts_2"));
    assert(!isValidName("") && !isValidName("../x") && !isValidName("a b") && !isValidName("1a"));
    assert(toSnake("SendReport") == "send_report" && toSnake("posts") == "posts");
    assert(toPascal("send_report") == "SendReport" && toPascal("SendReport") == "SendReport");
    assert(makeHandler("Posts").path == "source/app/handlers/posts.d");
    assert(makeCommand("SendReport").content.length > 0);
}

unittest {
    import std.file;
    auto dir = tempDir ~ "/laravel_d_generators_test";
    if (dir.exists) rmdirRecurse(dir);
    scope (exit) if (dir.exists) rmdirRecurse(dir);
    auto file = makeEvent("OrderShipped");
    assert(writeGenerated(dir, file));
    assert(!writeGenerated(dir, file));
    assert(writeGenerated(dir, file, true));
    assert(readTextFile(dir ~ "/" ~ file.path) == file.content);
}
