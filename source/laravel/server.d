// ---
// Copyright 2026 The laravel-d authors
// SPDX-License-Identifier: MIT
// ---

/// A threaded HTTP/1.1 server built on std.socket. One request per connection.
module laravel.server;

import core.thread;
import core.time;
import std.conv;
import std.socket;
import laravel.foundation;
import laravel.http;
import laravel.internal;
import laravel.support;

private enum maxHeaderSize = 16 * 1024;
private enum maxBodySize = 10 * 1024 * 1024;

/// Listen on `host:port` and serve `app` with a pool of worker threads. Does not return.
void serve(Application app, string host, ushort port, size_t workers = 8) {
    auto listener = new TcpSocket(AddressFamily.INET);
    listener.setOption(SocketOptionLevel.SOCKET, SocketOption.REUSEADDR, 1);
    listener.bind(new InternetAddress(host, port));
    listener.listen(256);
    printOut("laravel-d server running on http://" ~ host ~ ":" ~ port.to!string
        ~ " (" ~ workers.to!string ~ " workers). Press Ctrl+C to stop.\n");

    Thread[] pool;
    foreach (_; 0 .. workers) {
        auto t = new Thread({
            while (true) {
                Socket client;
                try client = listener.accept();
                catch (SocketException) continue;
                try handleConnection(app, client);
                catch (Exception e) printError("[server] " ~ e.msg ~ "\n");
                try client.close(); catch (Exception) {}
            }
        });
        t.isDaemon = false;
        t.start();
        pool ~= t;
    }
    foreach (t; pool) t.join();
}

private void handleConnection(Application app, Socket client) {
    client.setOption(SocketOptionLevel.SOCKET, SocketOption.RCVTIMEO, 10.seconds);
    client.setOption(SocketOptionLevel.SOCKET, SocketOption.SNDTIMEO, 10.seconds);

    Request req;
    try req = readRequest(client);
    catch (HttpException e) {
        writeResponse(client, new Response(e.msg, e.status, "text/plain; charset=utf-8"), false);
        return;
    }
    if (req is null) return;
    try { req.remoteAddr = client.remoteAddress.toAddrString; } catch (Exception) {}

    Response res;
    try {
        res = app.handle(req);
    } catch (Throwable e) {
        // A D `Error` (bounds check, assert) must not take the worker thread down with it.
        printError("[server] " ~ e.msg ~ "\n");
        res = Response.text("Server Error", 500);
    }
    writeResponse(client, res, req.method != "HEAD");
}

/// Parse one request off the socket. Returns null when the peer sent nothing.
private Request readRequest(Socket client) {
    ubyte[4096] chunk;
    ubyte[] data;
    ptrdiff_t headerEnd = -1;
    while (headerEnd < 0) {
        auto n = receiveRetrying(client, chunk[]);
        if (n == Socket.ERROR) return null;
        if (n == 0) return data.length ? throw400() : null;
        data ~= chunk[0 .. n];
        headerEnd = findHeaderEnd(data);
        if (headerEnd < 0 && data.length > maxHeaderSize)
            throw new HttpException(431, "Request header fields too large");
    }

    auto head = cast(string) data[0 .. headerEnd].idup;
    auto lines = head.splitBy("\r\n");
    auto requestLine = lines[0].splitBy(' ');
    if (requestLine.length != 3 || !requestLine[2].hasPrefix("HTTP/1."))
        throw new HttpException(400, "Bad request");

    auto req = new Request;
    req.method = requestLine[0];
    auto target = requestLine[1];
    if (target.length == 0 || target[0] != '/')
        throw new HttpException(400, "Bad request");
    auto q = target.indexOf('?');
    req.path = q < 0 ? target : target[0 .. q];
    req.rawQuery = q < 0 ? "" : target[q + 1 .. $];
    req.query = parseQuery(req.rawQuery);

    foreach (l; lines[1 .. $]) {
        auto colon = l.indexOf(':');
        if (colon <= 0) throw new HttpException(400, "Bad header");
        req.headers[l[0 .. colon].trim.toLowerAscii] = l[colon + 1 .. $].trim;
    }
    req.cookies = parseCookies(req.header("cookie"));

    // Clients such as curl wait for this before sending a large body.
    if (req.header("expect").toLowerAscii == "100-continue")
        sendAll(client, cast(const(ubyte)[]) "HTTP/1.1 100 Continue\r\n\r\n");

    if (req.header("transfer-encoding").length)
        throw new HttpException(501, "Chunked request bodies are not supported");

    size_t length;
    if (auto cl = "content-length" in req.headers) {
        try length = (*cl).to!size_t;
        catch (ConvException) throw new HttpException(400, "Bad Content-Length");
        if (length > maxBodySize) throw new HttpException(413, "Payload too large");
    }

    auto content = data[headerEnd + 4 .. $];
    while (content.length < length) {
        auto n = receiveRetrying(client, chunk[]);
        if (n <= 0) throw new HttpException(400, "Incomplete body");
        content ~= chunk[0 .. n];
    }
    req.content = cast(string) content[0 .. length].idup;
    return req;
}

private Request throw400() { throw new HttpException(400, "Bad request"); }

private ptrdiff_t findHeaderEnd(const ubyte[] data) {
    foreach (i; 0 .. data.length >= 4 ? data.length - 3 : 0)
        if (data[i] == '\r' && data[i + 1] == '\n' && data[i + 2] == '\r' && data[i + 3] == '\n')
            return i;
    return -1;
}

private string clean(string v) {
    return v.replaceText("\r", "").replaceText("\n", "");   // prevents header injection
}

private void writeResponse(Socket client, Response res, bool includeBody) {
    string o;
    o ~= "HTTP/1.1 " ~ res.status.to!string ~ " " ~ reasonPhrase(res.status) ~ "\r\n";
    foreach (k, v; res.headers) o ~= clean(k) ~ ": " ~ clean(v) ~ "\r\n";
    foreach (c; res.setCookies) o ~= "Set-Cookie: " ~ clean(c) ~ "\r\n";
    o ~= "X-Content-Type-Options: nosniff\r\n";
    o ~= "Content-Length: " ~ res.content.length.to!string ~ "\r\n";
    o ~= "Connection: close\r\n\r\n";
    sendAll(client, cast(const(ubyte)[]) o);
    if (includeBody && res.status != 204 && res.status != 304)
        sendAll(client, cast(const(ubyte)[]) res.content);
}

/// Returns true if the last system call was interrupted by a signal. D's garbage collector stops threads with signals,
/// so a thread that waits on a socket gets interrupted whenever another thread triggers a collection.
private bool wasInterrupted() {
    version (Posix) {
        import core.stdc.errno;
        return errno == EINTR;
    } else {
        return false;
    }
}

/// Like `Socket.receive`, but it tries again when a signal interrupted the call. Without this, a collection on
/// another thread can make a worker give up on a request that is still arriving.
private ptrdiff_t receiveRetrying(Socket client, void[] buffer) {
    while (true) {
        auto count = client.receive(buffer);
        if (count == Socket.ERROR && wasInterrupted()) continue;
        return count;
    }
}

private ptrdiff_t sendRetrying(Socket client, const(void)[] data) {
    while (true) {
        auto count = client.send(data);
        if (count == Socket.ERROR && wasInterrupted()) continue;
        return count;
    }
}

private void sendAll(Socket client, const(ubyte)[] data) {
    while (data.length) {
        auto n = sendRetrying(client, data);
        if (n <= 0) return;
        data = data[n .. $];
    }
}
