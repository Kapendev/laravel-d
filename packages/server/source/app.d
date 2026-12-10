void main(string[] args) {
    auto webPath = "public";
    if (!webPath.exists) webPath = ".";

    if (args.length == 1) args ~= "8383";
    if (args.length == 3) webPath = args[2];
    if (!args[1].isNumeric || args.length > 3) {
        writeln("Usage:\n  dub run laravel-d:server -- [port] [folder]");
        return;
    }
    if (!webPath.exists || !webPath.isDir) {
        writeln("Folder not found: ", webPath);
        return;
    }

    auto cgiArg = "localhost:" ~ args[1];
    chdir(webPath);
    writeln("Serving ", webPath, " at: http://" ~ cgiArg ~ "/");
    cgiMainImpl!requestHandler([args[0], "--listen", cgiArg]);
}

void requestHandler(Cgi cgi) {
    cgi.dispatcher!("/".serveStaticFileDirectory("./", true));
}

import arsd.cgi;
import std.stdio;
import std.file;
import std.string;
