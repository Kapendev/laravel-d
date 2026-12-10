// ---
// Copyright 2026 The laravel-d authors
// SPDX-License-Identifier: MIT
// ---

/// A typed event dispatcher.
module laravel.events;

import core.sync.mutex;
import laravel.internal;

final class EventDispatcher {
    private void delegate(Object)[][TypeInfo] listeners;
    private Mutex lock;

    this() { lock = new Mutex; }

    /// Register a listener for events of type `E`. `E` must be a class.
    void listen(E, L)(L listener) if (is(E == class)) {
        auto dg = delegateOf(listener);
        synchronized (lock)
            listeners[typeid(E)] ~= (Object o) { dg(cast(E) o); };
    }

    /// Call every listener registered for `event`'s exact type, in registration order.
    void dispatch(E)(E event) if (is(E == class)) {
        void delegate(Object)[] snapshot;
        synchronized (lock)
            if (auto p = typeid(E) in listeners) snapshot = (*p).dup;
        foreach (l; snapshot) l(event);
    }
}

unittest {
    static class Ping { int n; this(int n) { this.n = n; } }
    auto d = new EventDispatcher;
    int total;
    d.listen!Ping((Ping p) { total += p.n; });
    d.listen!Ping((Ping p) { total += 10; });
    d.dispatch(new Ping(1));
    assert(total == 11);
}
