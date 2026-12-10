# Bindings

Hand made bindings to C libraries.

* [libpq](libpq.d): PostgreSQL's client library. The library is loaded when the program runs (with `loadLibpq`), so nothing is linked and programs that do not use PostgreSQL do not need it installed.

The names are the same as in the C headers, so the C documentation applies.
Only the commonly used part of each library is bound. Add the rest when you need it.
