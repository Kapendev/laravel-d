// ---
// Copyright 2026 The laravel-d authors
// SPDX-License-Identifier: MIT
// ---

/// Small helpers for the framework itself. They are not exported by `import laravel;`.
///
/// They replace Phobos modules that are slow to compile and that users pay for on every `import laravel;`:
/// `std.string` and `std.uni` (only needed for non-ASCII text), `std.file` (pulls in all of `std.datetime`),
/// `std.path`, `std.stdio`, `std.algorithm` and `std.functional.toDelegate`. The names differ from Phobos on purpose,
/// so a program that imports both never sees a clash.
module laravel.internal;

import core.stdc.stdio;
import core.stdc.stdlib;
import core.stdc.string;
import core.stdc.time;
version (Windows) {
    import core.sys.windows.winbase;
    import core.sys.windows.windef;
} else {
    import core.sys.posix.sys.stat;
    import core.sys.posix.unistd;
}

// --- Lists

/// Returns true if the list has the item.
bool contains(const(string)[] items, string item) {
    foreach (candidate; items) {
        if (candidate == item) return true;
    }
    return false;
}

/// Returns the keys of a map in alphabetical order.
string[] sortedKeys(V)(V[string] map) {
    string[] keys;
    foreach (key; map.byKey) {
        // Insertion sort. The lists are short.
        size_t position = keys.length;
        while (position > 0 && keys[position - 1] > key) position -= 1;
        keys = keys[0 .. position] ~ key ~ keys[position .. $];
    }
    return keys;
}

/// Joins the items with the separator between them.
string joinBy(const(string)[] items, string separator) {
    string result;
    foreach (i, item; items) {
        if (i != 0) result ~= separator;
        result ~= item;
    }
    return result;
}

/// Replaces every match of `from` with `to`.
string replaceText(string text, string from, string to) {
    if (from.length == 0) return text;
    string result;
    size_t start = 0;
    while (true) {
        auto offset = text[start .. $].indexOf(from);
        if (offset < 0) break;
        result ~= text[start .. start + offset] ~ to;
        start += offset + from.length;
    }
    return result ~ text[start .. $];
}

/// Repeats the text.
string repeatText(string text, size_t count) {
    string result;
    foreach (_; 0 .. count) result ~= text;
    return result;
}

// --- Files
// These replace `std.file`, which imports all of `std.datetime` and costs a third of an `import laravel;`.
// NOTE: The Windows branches have not been run on a real Windows machine.

/// Returns the text with a zero at the end, the way C wants it.
const(char)* cString(string text) {
    return (text ~ '\0').ptr;
}

version (Windows) {
    private bool attributes(string path, out uint result) {
        result = GetFileAttributesA(cString(path));
        return result != INVALID_FILE_ATTRIBUTES;
    }

    /// Returns true if the path is a file or a folder.
    bool fileExists(string path) {
        uint a;
        return attributes(path, a);
    }

    /// Returns true if the path is a regular file.
    bool isRegularFile(string path) {
        uint a;
        return attributes(path, a) && (a & FILE_ATTRIBUTE_DIRECTORY) == 0;
    }

    /// Returns true if the path is a folder.
    bool isDirectory(string path) {
        uint a;
        return attributes(path, a) && (a & FILE_ATTRIBUTE_DIRECTORY) != 0;
    }

    private bool makeDirectory(string path) {
        return CreateDirectoryA(cString(path), null) != 0;
    }

    /// Returns the folder the program runs in.
    string currentDirectory() {
        char[4096] buffer;
        auto length = GetCurrentDirectoryA(cast(uint) buffer.length, buffer.ptr);
        return buffer[0 .. length].idup;
    }
} else {
    private bool statOf(string path, out stat_t info) {
        return stat(cString(path), &info) == 0;
    }

    bool fileExists(string path) {
        stat_t info;
        return statOf(path, info);
    }

    bool isRegularFile(string path) {
        stat_t info;
        return statOf(path, info) && S_ISREG(info.st_mode);
    }

    bool isDirectory(string path) {
        stat_t info;
        return statOf(path, info) && S_ISDIR(info.st_mode);
    }

    private bool makeDirectory(string path) {
        return mkdir(cString(path), 493) == 0;      // 493 is 0755.
    }

    string currentDirectory() {
        char[4096] buffer;
        auto result = getcwd(buffer.ptr, buffer.length);
        return result is null ? "." : buffer[0 .. strlen(buffer.ptr)].idup;
    }
}

/// Creates a folder and the folders above it, like `mkdir -p`.
void makeDirectories(string path) {
    string built;
    foreach (i, c; path) {
        if (c == '/' || c == '\\') {
            if (built.length > 0 && !isDirectory(built)) makeDirectory(built);
        }
        built ~= c;
    }
    if (built.length > 0 && !isDirectory(built) && !makeDirectory(built)) {
        throw new Exception("Could not create the folder " ~ path ~ ".");
    }
}

/// Reads a whole file. The bytes are not checked, so this works for images and for text.
/// This is what replaces `std.file.read` and `std.file.readText`.
string readTextFile(string path) {
    auto file = fopen(cString(path), "rb");
    if (file is null) throw new Exception("Could not open " ~ path ~ ".");
    scope (exit) fclose(file);
    char[] result;
    char[4096] chunk;
    while (true) {
        auto count = fread(chunk.ptr, 1, chunk.length, file);
        if (count == 0) break;
        result ~= chunk[0 .. count];
    }
    return cast(string) result;
}

/// Writes a whole file, replacing the old one. Throws if it cannot be written.
void writeFile(string path, const(void)[] data) {
    auto file = fopen(cString(path), "wb");
    if (file is null) throw new Exception("Could not write " ~ path ~ ".");
    auto written = data.length ? fwrite(data.ptr, 1, data.length, file) : 0;
    auto closed = fclose(file);
    if (written != data.length || closed != 0) throw new Exception("Could not write all of " ~ path ~ ".");
}

/// Makes a path absolute with the folder the program runs in. `"."` is the folder itself.
string absolutePathOf(string path) {
    string result;
    if (path.length == 0 || path == ".") {
        result = currentDirectory();
    } else if (path[0] == '/' || path[0] == '\\' || (path.length > 1 && path[1] == ':')) {
        result = path;
    } else {
        result = currentDirectory() ~ "/" ~ (path.hasPrefix("./") ? path[2 .. $] : path);
    }
    while (result.length > 1 && (result[$ - 1] == '/' || result[$ - 1] == '\\')) result = result[0 .. $ - 1];
    return result;
}

/// Returns the extension of a file name with the dot, such as `".css"`, or an empty string.
string extensionOf(string path) {
    foreach_reverse (i, c; path) {
        if (c == '/' || c == '\\') return "";
        if (c == '.') return i == 0 || path[i - 1] == '/' ? "" : path[i .. $];
    }
    return "";
}

/// Returns the folder part of a path: everything before the last slash.
string folderOf(string path) {
    foreach_reverse (i, c; path) {
        if (c == '/' || c == '\\') return i == 0 ? path[0 .. 1] : path[0 .. i];
    }
    return ".";
}

// --- Output
// These replace `std.stdio`. Every write is flushed, because they are used for messages and not for bulk output.

/// Prints text to the standard output.
void printOut(string text) {
    fwrite(text.ptr, 1, text.length, stdout);
    fflush(stdout);
}

/// Prints text to the standard error output.
void printError(string text) {
    fwrite(text.ptr, 1, text.length, stderr);
    fflush(stderr);
}

// --- Time

/// The hour and the minute of the clock on the wall.
struct ClockTime {
    int hour;
    int minute;
}

/// Returns the local time of day.
ClockTime localClockTime() {
    auto seconds = time(null);
    auto parts = localtime(&seconds);
    return ClockTime(parts.tm_hour, parts.tm_min);
}

// --- ASCII Text Helpers
// These replace `std.string` and `std.uni`, which are slow to compile and only matter for non-ASCII text.
// Everything the framework parses (HTTP, `.env`, routes, commands) is ASCII.

/// Returns true if the text starts with the prefix.
bool hasPrefix(string text, string prefix) {
    return text.length >= prefix.length && text[0 .. prefix.length] == prefix;
}

/// Returns the index of the first match, or -1.
ptrdiff_t indexOf(string text, char item) {
    foreach (i, c; text) {
        if (c == item) return i;
    }
    return -1;
}

/// Returns the index of the first match, or -1.
ptrdiff_t indexOf(string text, string item) {
    if (item.length == 0) return 0;
    if (item.length > text.length) return -1;
    foreach (i; 0 .. text.length - item.length + 1) {
        if (text[i .. i + item.length] == item) return i;
    }
    return -1;
}

/// Removes spaces, tabs and line breaks from both ends.
string trim(string text) {
    size_t start = 0;
    size_t stop = text.length;
    while (start < stop && isSpace(text[start])) start += 1;
    while (stop > start && isSpace(text[stop - 1])) stop -= 1;
    return text[start .. stop];
}

private bool isSpace(char c) {
    return c == ' ' || c == '\t' || c == '\r' || c == '\n';
}

/// Converts the ASCII letters to lower case.
string toLowerAscii(string text) {
    foreach (i, c; text) {
        if (c >= 'A' && c <= 'Z') {
            auto result = text.dup;
            foreach (j; i .. result.length) {
                if (result[j] >= 'A' && result[j] <= 'Z') result[j] += 'a' - 'A';
            }
            return cast(string) result;
        }
    }
    return text;
}

/// Converts the ASCII letters to upper case.
string toUpperAscii(string text) {
    foreach (i, c; text) {
        if (c >= 'a' && c <= 'z') {
            auto result = text.dup;
            foreach (j; i .. result.length) {
                if (result[j] >= 'a' && result[j] <= 'z') result[j] -= 'a' - 'A';
            }
            return cast(string) result;
        }
    }
    return text;
}

/// Splits the text at every separator. Empty parts are kept.
string[] splitBy(string text, char separator) {
    string[] result;
    size_t start = 0;
    foreach (i, c; text) {
        if (c == separator) {
            result ~= text[start .. i];
            start = i + 1;
        }
    }
    result ~= text[start .. $];
    return result;
}

/// Splits the text at every separator. Empty parts are kept.
string[] splitBy(string text, string separator) {
    string[] result;
    size_t start = 0;
    while (true) {
        auto offset = text[start .. $].indexOf(separator);
        if (offset < 0 || separator.length == 0) break;
        result ~= text[start .. start + offset];
        start += offset + separator.length;
    }
    result ~= text[start .. $];
    return result;
}

/// Splits the text into lines. Both `\n` and `\r\n` end a line, and a final line break adds no empty line.
string[] splitLines(string text) {
    auto result = text.splitBy('\n');
    if (result.length && result[$ - 1].length == 0) result = result[0 .. $ - 1];
    foreach (ref line; result) {
        if (line.length && line[$ - 1] == '\r') line = line[0 .. $ - 1];
    }
    return result;
}

/// Wraps a function pointer in a delegate. Delegates are returned unchanged.
/// This replaces `std.functional.toDelegate`, which is slow to compile because it generates code with `std.format`.
auto delegateOf(F)(F value) {
    import std.traits;
    static if (is(F == delegate)) {
        return value;
    } else {
        static struct Wrapper {
            F target;
            ReturnType!F call(Parameters!F args) {
                return target(args);
            }
        }
        auto wrapper = new Wrapper(value);
        return &wrapper.call;
    }
}

/// Returns an environment variable, or null if it is not set.
string getEnvironment(string name) {
    auto buffer = new char[name.length + 1];
    buffer[0 .. name.length] = name[];
    buffer[name.length] = '\0';
    auto value = getenv(buffer.ptr);
    return value is null ? null : value[0 .. strlen(value)].idup;
}

// The ASCII helpers.
unittest {
    assert("hello".hasPrefix("he") && !"he".hasPrefix("hello"));
    assert("a=b".indexOf('=') == 1 && "abc".indexOf('z') == -1 && "a\r\nb".indexOf("\r\n") == 1);
    assert("  a b \n".trim == "a b" && "".trim == "");
    assert("Content-Type".toLowerAscii == "content-type" && "post".toUpperAscii == "POST");
    assert("a/b//c".splitBy('/') == ["a", "b", "", "c"] && "a\r\nb".splitBy("\r\n") == ["a", "b"]);
    assert("one\ntwo\r\nthree\n".splitLines == ["one", "two", "three"] && "".splitLines.length == 0);
}

// The list helpers.
unittest {
    assert(["a", "b"].contains("b") && !["a"].contains("z") && !(string[]).init.contains("a"));
    assert(["b": 1, "a": 2, "c": 3].sortedKeys == ["a", "b", "c"]);
    assert(["a", "b", "c"].joinBy(", ") == "a, b, c" && (string[]).init.joinBy(",") == "");
    assert("a-b-c".replaceText("-", "+") == "a+b+c" && "abc".replaceText("x", "y") == "abc" && "xx".replaceText("x", "") == "");
    assert("ab".repeatText(3) == "ababab" && "-".repeatText(0) == "");
}

// Paths.
unittest {
    assert(extensionOf("/a/b.css") == ".css" && extensionOf("/a.b/c") == "" && extensionOf("/a/.hidden") == "" && extensionOf("x.tar.gz") == ".gz");
    assert(folderOf("/a/b/c.d") == "/a/b" && folderOf("c.d") == "." && folderOf("/c.d") == "/");
    assert(absolutePathOf("/x/y/") == "/x/y" && absolutePathOf(".") == currentDirectory());
    assert(absolutePathOf("sub/dir") == currentDirectory() ~ "/sub/dir" && absolutePathOf("./sub") == currentDirectory() ~ "/sub");
}

// Files: they are written, read back, and folders are made on the way.
unittest {
    import std.file;
    auto root = tempDir ~ "/laravel_d_internal_test";
    if (root.exists) rmdirRecurse(root);
    scope (exit) if (root.exists) rmdirRecurse(root);

    assert(!fileExists(root));
    makeDirectories(root ~ "/a/b/c");
    makeDirectories(root ~ "/a/b/c");                       // Again is fine.
    assert(isDirectory(root ~ "/a/b/c") && !isRegularFile(root ~ "/a/b/c"));
    writeFile(root ~ "/a/file.bin", "héllo\0world");        // Zero bytes and UTF-8 survive.
    assert(isRegularFile(root ~ "/a/file.bin") && !isDirectory(root ~ "/a/file.bin") && fileExists(root ~ "/a/file.bin"));
    assert(readTextFile(root ~ "/a/file.bin") == "héllo\0world");
    writeFile(root ~ "/empty", "");
    assert(readTextFile(root ~ "/empty") == "");
    auto big = repeatText("0123456789", 3000);               // More than one chunk.
    writeFile(root ~ "/big", big);
    assert(readTextFile(root ~ "/big") == big);
    try {
        readTextFile(root ~ "/missing");
        assert(0);
    } catch (Exception e) {
        assert(e.msg.hasPrefix("Could not open"));
    }
}

// The clock gives sensible numbers.
unittest {
    auto now = localClockTime();
    assert(now.hour >= 0 && now.hour < 24 && now.minute >= 0 && now.minute < 60);
}
