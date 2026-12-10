// [Setup Script]
// Creates a new laravel-d project in the current folder from the embedded template.

import std.algorithm;
import std.file;
import std.path;
import std.stdio;
import std.string;

enum dubFile = "dub.json";
enum mainFile = "source/main.d";

/// The files that are only part of the frontend.
enum frontendPaths = ["resources/", "public/", "package.json", "tsconfig.json", "vite.config.ts"];

struct TemplateFile {
    string path;
    string target;
    immutable(ubyte)[] bytes;
}

/// Builds the embedded file list at compile time from the manifest.
TemplateFile[] templateFiles() {
    enum manifest = import("template/manifest.txt");
    TemplateFile[] result;
    static foreach (path; manifest.lineSplitter) {
        static if (path.length) {
            result ~= TemplateFile(path, path == "gitignore.template" ? ".gitignore" : path, cast(immutable(ubyte)[]) import("template/" ~ path));
        }
    }
    return result;
}

int main(string[] args) {
    auto isApiOnly = args.canFind("api");
    auto isFirstRun = !mainFile.exists;
    auto createdCount = 0;
    auto skippedCount = 0;

    foreach (file; templateFiles) {
        if (isApiOnly && frontendPaths.canFind!((p, f) => f.startsWith(p))(file.path)) continue;
        auto isDubFile = file.target == dubFile;
        if (file.target.exists && !(isDubFile && isFirstRun)) {
            skippedCount += 1;
            continue;
        }
        auto folder = file.target.dirName;
        if (!folder.exists) mkdirRecurse(folder);
        std.file.write(file.target, file.bytes);
        createdCount += 1;
    }
    foreach (folder; ["storage/logs", "storage/framework/sessions", "storage/app/public"]) {
        if (!folder.exists) mkdirRecurse(folder);
    }
    writeln("Created ", createdCount, " files and skipped ", skippedCount, " that already exist.");
    writeln("Next steps:");
    writeln("  cp .env.example .env");
    writeln("  dub run -- key:generate");
    writeln("  dub run");
    return 0;
}
