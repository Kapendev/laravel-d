module main;

import laravel;
import app.bootstrap.app;

// Creates a main function that runs the application.
// Without arguments the HTTP server starts. Try `dub run -- list` to see the commands.
mixin runApp!options;
