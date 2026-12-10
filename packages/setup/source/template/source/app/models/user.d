module app.models.user;

import std.conv;
import std.datetime;
import std.typecons;
import laravel;

struct User {
    long id;
    string name;
    string email;
    Nullable!SysTime emailVerifiedAt;
    @Hidden string password;
    @Hidden Nullable!string rememberToken;
    SysTime createdAt;
    SysTime updatedAt;

    /// Identifier stored in the session by `Auth.login`.
    string authIdentifier() const { return id.to!string; }
}
