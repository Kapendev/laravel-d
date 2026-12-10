// ---
// Copyright 2026 The laravel-d authors
// SPDX-License-Identifier: MIT
// ---

/// Public helpers: randomness, escaping, URL encoding and parsing of requests.
module laravel.support;

import std.base64;
import std.ascii;
import std.conv;
import laravel.internal;

private immutable hexDigits = "0123456789ABCDEF";

/// Cryptographically secure random bytes, read from the operating system.
ubyte[] randomBytes(size_t n) {
    auto buffer = new ubyte[n];
    version (Windows) {
        // RtlGenRandom. NOTE: This path has not been tested on a real Windows machine.
        if (!SystemFunction036(buffer.ptr, cast(uint) n))
            throw new Exception("Unable to read secure random bytes.");
    } else {
        import core.stdc.stdio;

        auto urandom = fopen("/dev/urandom", "rb");
        if (urandom is null) throw new Exception("Unable to read secure random bytes.");
        scope (exit) fclose(urandom);
        if (n != 0 && fread(buffer.ptr, 1, n, urandom) != n)
            throw new Exception("Unable to read secure random bytes.");
    }
    return buffer;
}

version (Windows) {
    pragma(lib, "advapi32");
    extern (Windows) ubyte SystemFunction036(void* buffer, uint length) nothrow @nogc;
}

/// A URL-safe random token (used for session ids and CSRF tokens).
string randomToken(size_t bytes = 32) {
    return Base64.encode(randomBytes(bytes)).idup.replaceText("+", "-").replaceText("/", "_").replaceText("=", "");
}

/// Compare two strings without leaking where they differ through timing.
bool constantTimeEquals(string a, string b) {
    if (a.length != b.length)
        return false;
    ubyte diff = 0;
    foreach (i; 0 .. a.length)
        diff |= cast(ubyte)(a[i] ^ b[i]);
    return diff == 0;
}

/// Escape text for safe use in HTML content and attribute values.
string escapeHtml(string s) {
    string o;
    foreach (c; s) {
        switch (c) {
        case '&': o ~= "&amp;"; break;
        case '<': o ~= "&lt;"; break;
        case '>': o ~= "&gt;"; break;
        case '"': o ~= "&quot;"; break;
        case '\'': o ~= "&#039;"; break;
        default: o ~= c;
        }
    }
    return o;
}

/// Percent-decode a URL component. `plusAsSpace` is for form and query strings.
string urlDecode(string s, bool plusAsSpace = true) {
    char[] o;
    for (size_t i = 0; i < s.length; i++) {
        char c = s[i];
        if (c == '+' && plusAsSpace)
            o ~= ' ';
        else if (c == '%' && i + 2 < s.length && isHexDigit(s[i + 1]) && isHexDigit(s[i + 2])) {
            o ~= cast(char) s[i + 1 .. i + 3].to!ubyte(16);
            i += 2;
        } else
            o ~= c;
    }
    return cast(string) o;
}

/// Percent-encode a URL component.
string urlEncode(string s) {

    string o;
    foreach (char c; s) {
        if (isAlphaNum(c) || c == '-' || c == '_' || c == '.' || c == '~')
            o ~= c;
        else
            o ~= ['%', hexDigits[(cast(ubyte) c) >> 4], hexDigits[(cast(ubyte) c) & 15]];
    }
    return o;
}

/// Parse `a=1&b=2` into a map. Later duplicates win.
string[string] parseQuery(string query) {
    string[string] result;
    if (query.length == 0)
        return result;
    foreach (pair; query.splitBy('&')) {
        if (pair.length == 0)
            continue;
        auto eq = pair.indexOf('=');
        if (eq < 0)
            result[urlDecode(pair)] = "";
        else
            result[urlDecode(pair[0 .. eq])] = urlDecode(pair[eq + 1 .. $]);
    }
    return result;
}

/// Parse a `Cookie:` request header.
string[string] parseCookies(string header) {
    string[string] result;
    foreach (part; header.splitBy(';')) {
        auto p = part.trim;
        auto eq = p.indexOf('=');
        if (eq <= 0)
            continue;
        result[p[0 .. eq]] = urlDecode(p[eq + 1 .. $], false);
    }
    return result;
}

unittest {
    assert(urlDecode("a%20b+c") == "a b c");
    assert(urlDecode("100%") == "100%");
    assert(urlDecode("%zz") == "%zz");
    assert(parseQuery("a=1&b=x%26y")["b"] == "x&y");
    assert(parseCookies("a=1; b=2")["b"] == "2");
    assert(escapeHtml("<a href=\"x\">") == "&lt;a href=&quot;x&quot;&gt;");
    assert(constantTimeEquals("abc", "abc") && !constantTimeEquals("abc", "abd"));
    assert(randomToken().length > 30);
}
