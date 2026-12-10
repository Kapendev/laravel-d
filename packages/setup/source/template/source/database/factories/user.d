module database.factories.user;

import std.datetime;
import std.typecons;
import laravel;
import app.models.user;

/// Passwords are an unusable random token until a hashing implementation is plugged in.
Factory!User userFactory() {
    return Factory!User((Faker fake) {
        User u;
        u.name = fake.name();
        u.email = fake.uniqueEmail();
        u.emailVerifiedAt = Clock.currTime;
        u.password = randomToken();
        u.createdAt = u.updatedAt = Clock.currTime;
        return u;
    });
}

Factory!User unverified(Factory!User f) {
    return f.state((ref User u) { u.emailVerifiedAt = Nullable!(typeof(u.createdAt)).init; });
}
