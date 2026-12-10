/// This example shows how to write console commands and how to schedule them.
/// Try: `./app greet Ada --shout`, `./app list` and `./app schedule:list`.

import laravel;
import std.uni;

final class Greet : Command {
    override string name() { return "greet"; }
    override string description() { return "Greet someone (--shout to be loud)"; }
    override int run(Console console) {
        if (console.arguments.length == 0) {
            console.error("Who should I greet?");
            return 1;
        }
        auto text = "Hello, " ~ console.arguments[0] ~ "!";
        console.line(console.hasOption("shout") ? text.toUpper : text);
        return 0;
    }
}

Options options() {
    Options result;
    result.commands = [new Greet];
    // `schedule:run` runs the due tasks. Call it every minute from cron.
    result.schedule = (Schedule schedule) {
        schedule.command("greet").dailyAt("09:30");
    };
    return result;
}

mixin runApp!options;
