module app.listeners.example;

import std.stdio;
import app.events.example;

void handleExample(ExampleEvent e) {
    stderr.writeln("Example event received id=", e.id);
}
