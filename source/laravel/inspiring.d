// ---
// Copyright 2026 The laravel-d authors
// SPDX-License-Identifier: MIT
// ---

module laravel.inspiring;

private immutable string[] quotes = [
    "Simplicity is the essence of happiness. - Cedric Bledsoe",
    "Act only according to that maxim whereby you can, at the same time, will that it should become a universal law. - Immanuel Kant",
    "An unexamined life is not worth living. - Socrates",
    "Waste no more time arguing what a good man should be. Be one. - Marcus Aurelius",
    "It is not the man who has too little, but the man who craves more, that is poor. - Seneca",
    "Well begun is half done. - Aristotle",
    "Smile, breathe, and go slowly. - Thich Nhat Hanh",
    "Because you are alive, everything is possible. - Thich Nhat Hanh",
    "Nothing in life is to be feared, it is only to be understood. - Marie Curie",
];

/// A random inspiring quote.
string quote() {
    import std.random;
    return quotes[uniform(0, quotes.length)];
}
