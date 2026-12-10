// ---
// Copyright 2026 The laravel-d authors
// SPDX-License-Identifier: MIT
// ---

/// Model helpers: JSON serialization with hidden fields, and factories with a fake data generator.
module laravel.model;

import std.conv;
import std.json;
import std.traits;
import std.random;

/// Mark a model field to be omitted from JSON output (passwords, tokens).
struct Hidden {}

/// Serialize a struct to JSON, skipping `@Hidden` fields. `Nullable!T` fields become `null` when empty.
JSONValue serialize(T)(const T model) if (is(T == struct)) {
    JSONValue obj = JSONValue(string[string].init);
    static foreach (name; FieldNameTuple!T) {
        static if (!hasUDA!(__traits(getMember, T, name), Hidden))
            obj[name] = fieldJson(__traits(getMember, model, name));
    }
    return obj;
}

private JSONValue fieldJson(F)(const F value) {
    // Nullable-like types (`std.typecons.Nullable`) and date types (`SysTime`) are matched by their members
    // so this module does not have to import them.
    static if (__traits(hasMember, F, "isNull") && __traits(hasMember, F, "get"))
        return value.isNull ? JSONValue(null) : fieldJson(value.get);
    else static if (__traits(hasMember, F, "toISOExtString"))
        return JSONValue(value.toISOExtString);
    else static if (isSomeString!F)
        return JSONValue(value.to!string);
    else static if (isArray!F) {
        JSONValue[] items;
        foreach (item; value) items ~= fieldJson(item);
        return JSONValue(items);
    }
    else static if (isIntegral!F || isFloatingPoint!F || isBoolean!F)
        return JSONValue(value);
    else static if (is(F == struct))
        return serialize(value);
    else
        return JSONValue(value.to!string);
}

/// Deterministic-enough fake data for factories and seeders.
final class Faker {
    private static immutable first = ["Ada", "Grace", "Linus", "Alan", "Margaret", "Dennis", "Barbara", "Ken"];
    private static immutable last = ["Lovelace", "Hopper", "Torvalds", "Turing", "Hamilton", "Ritchie", "Liskov", "Thompson"];
    private bool[string] used;
    private uint counter;

    private size_t pick(size_t n) {
        return uniform(0, n);
    }

    /// Returns a fake name.
    string name() { return first[pick(first.length)] ~ " " ~ last[pick(last.length)]; }

    /// An email address that has not been returned by this Faker before.
    string uniqueEmail() {
        string e;
        do e = (first[pick(first.length)] ~ "." ~ last[pick(last.length)] ~ (++counter).to!string ~ "@example.com");
        while (e in used);
        used[e] = true;
        return e;
    }

}

/// Builds model instances from a definition, with named states.
struct Factory(T) {
    T delegate(Faker) definition;
    void delegate(ref T)[] states;
    private Faker faker;

    this(T delegate(Faker) definition) { this.definition = definition; }

    /// Returns a copy of the factory with an extra state applied after the definition.
    Factory!T state(void delegate(ref T) s) {
        auto copy = this;
        // Build a new array. Appending could write into memory that another copy still uses.
        copy.states = states ~ s;
        return copy;
    }

    /// Build one instance, then apply states and the optional override.
    T make(void delegate(ref T) override_ = null) {
        if (faker is null) faker = new Faker;
        auto model = definition(faker);
        foreach (s; states) s(model);
        if (override_ !is null) override_(model);
        return model;
    }

    /// Builds many instances.
    T[] makeMany(size_t count) {
        T[] result;
        foreach (_; 0 .. count) result ~= make();
        return result;
    }
}

unittest {
    import std.datetime;
    import std.typecons;

    struct U {
        long id;
        string name;
        @Hidden string password;
        Nullable!SysTime verified;
    }
    U u; u.id = 3; u.name = "A"; u.password = "secret";
    auto j = serialize(u);
    assert(j["name"].str == "A" && ("password" in j.object) is null && j["verified"].isNull);

    auto f = Factory!U((Faker fake) { U x; x.name = fake.name(); return x; });
    assert(f.make().name.length > 0);
    assert(f.state((ref U x) { x.name = "Fixed"; }).make().name == "Fixed");
    // States of derived factories do not clobber each other.
    auto base = Factory!U((Faker fake) { U x; return x; });
    auto a = base.state((ref U x) { x.name = "A"; });
    auto b = base.state((ref U x) { x.name = "B"; });
    assert(a.make().name == "A" && b.make().name == "B");

    struct W { int[] numbers; }
    assert(serialize(W([1, 2]))["numbers"].array.length == 2);
    auto fk = new Faker;
    assert(fk.uniqueEmail() != fk.uniqueEmail());
}
