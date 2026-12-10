/// This example shows how to dispatch events and listen to them.
/// Run it with `./app ship` and read the output.

import laravel;
import std.stdio;

// Events are plain classes.
final class OrderShipped {
    int orderId;
    this(int orderId) { this.orderId = orderId; }
}

final class Ship : Command {
    override string name() { return "ship"; }
    override string description() { return "Ship an order"; }
    override int run(Console console) {
        // A command can reach the application through the console.
        auto app = cast(Application) console.app;
        app.events.dispatch(new OrderShipped(42));
        return 0;
    }
}

Options options() {
    Options result;
    result.commands = [new Ship];
    result.listeners = (EventDispatcher events) {
        // Listeners run in the order they were added.
        events.listen!OrderShipped((OrderShipped event) {
            writeln("Sending email for order ", event.orderId);
        });
        events.listen!OrderShipped((OrderShipped event) {
            writeln("Updating stock for order ", event.orderId);
        });
    };
    return result;
}

mixin runApp!options;
