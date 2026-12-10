module app.listeners.all;

import laravel;
import app.events.example;
import app.listeners.example;

void listeners(EventDispatcher events) {
    events.listen!ExampleEvent(&handleExample);
}
