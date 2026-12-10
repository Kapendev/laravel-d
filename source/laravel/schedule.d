// ---
// Copyright 2026 The laravel-d authors
// SPDX-License-Identifier: MIT
// ---

/// A small task scheduler: declare tasks, then run `schedule:run` every minute from cron.
module laravel.schedule;

import std.conv;
import laravel.internal;

final class ScheduledTask {
    string command;
    private string spec = "* * * * *";

    this(string command) { this.command = command; }

    /// Runs every minute.
    ScheduledTask everyMinute()      { spec = "* * * * *"; return this; }
    /// Runs every five minutes.
    ScheduledTask everyFiveMinutes() { spec = "*/5 * * * *"; return this; }
    /// Runs at the start of every hour.
    ScheduledTask hourly()           { spec = "0 * * * *"; return this; }
    /// Runs every day at midnight.
    ScheduledTask daily()            { spec = "0 0 * * *"; return this; }

    /// Runs every day at the given time, for example `"09:30"`.
    ScheduledTask dailyAt(string hhmm) {
        auto p = hhmm.splitBy(':');
        if (p.length != 2) throw new Exception("dailyAt expects a time like \"09:30\", got \"" ~ hhmm ~ "\".");
        spec = p[1].to!int.to!string ~ " " ~ p[0].to!int.to!string ~ " * * *";

        return this;
    }

    /// The cron expression, for `schedule:list`.
    string expression() const { return spec; }

    /// Returns true if the task should run at the given time.
    bool isDue(int hour, int minute) {
        auto f = spec.splitBy(' ');
        return field(f[0], minute) && field(f[1], hour);
    }

    private static bool field(string f, int value) {
        if (f == "*") return true;
        if (f.length > 2 && f[0 .. 2] == "*/") return value % f[2 .. $].to!int == 0;
        return f.to!int == value;
    }
}

final class Schedule {
    ScheduledTask[] tasks;

    /// Schedules a console command.
    ScheduledTask command(string name) {
        auto t = new ScheduledTask(name);
        tasks ~= t;
        return t;
    }
}

unittest {
        auto s = new Schedule;
    auto t = s.command("inspire").hourly();
    assert(t.isDue(5, 0));
    assert(!t.isDue(5, 1));
    assert(s.command("x").dailyAt("09:30").isDue(9, 30));
    assert(s.command("y").everyFiveMinutes().isDue(9, 10));
}
