module app.commands.all;

import laravel;
import app.commands.inspire;

Command[] commands() { return [new Inspire]; }

void schedule(Schedule s) {
    s.command("inspire").hourly();
}
