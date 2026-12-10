module app.commands.inspire;

import laravel;

/// Display an inspiring quote.
final class Inspire : Command {
    override string name() { return "inspire"; }
    override string description() { return "Display an inspiring quote"; }
    override int run(Console console) {
        console.line(quote());
        return 0;
    }
}
