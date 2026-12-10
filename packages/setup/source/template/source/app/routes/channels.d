module app.routes.channels;

import laravel;

void routes(Channels channel) {
    channel.privateChannel("example-channel", (Request r) => true);
}
