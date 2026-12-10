# Cheatsheet: Laravel to laravel-d

What you would write in Laravel, and what you write here. Read down the middle column and you know the right-hand one.
Names stay close to Laravel where D allows it. The differences are listed at the bottom.

`import laravel;` is enough for everything below, except `laravel.inertia`, `laravel.testing`, `laravel.postgres` and `laravel.query`, which you import when you need them.

## Routing

| Task | Laravel | laravel-d |
| --- | --- | --- |
| A GET route | `Route::get('/users/{id}', fn)` | `route.get("/users/{id}", (Request request) => ...)` |
| Other verbs | `post`, `put`, `patch`, `delete` | `post`, `put`, `patch`, `del` |
| Name a route | `->name('users.show')` | `.named("users.show")` |
| URL of a route | `route('users.show', ['id' => 7])` | `router.url("users.show", ["id": "7"])` |
| A group | `Route::prefix('admin')->middleware(...)->group(fn)` | `route.group("/admin", [middleware], (Router admin) { ... })` |
| No route matched | `Route::fallback(fn)` | `route.fallback(delegate Response(Request r) { ... })` |
| A function as handler | `[Controller::class, 'show']` | `&show` (a `Response show(Request request)` function) |

## Request

| Task | Laravel | laravel-d |
| --- | --- | --- |
| Route parameter | `$request->route('id')` | `request.param("id")` |
| Query, form or JSON value | `$request->input('name', 'x')` | `request.input("name", "x")` |
| Everything as one object | `$request->all()` | `request.all()` (a `JSONValue`) |
| Query string only | `$request->query('q')` | `request.query["q"]` |
| JSON body | `$request->json()` | `request.json()` |
| A header | `$request->header('X-Id')` | `request.header("x-id")` |
| A cookie | `$request->cookie('a')` | `request.cookies["a"]` |
| Method and path | `$request->method()`, `->path()` | `request.method`, `request.path` |
| Wants JSON? | `$request->expectsJson()` | `request.wantsJson()` |

## Response

| Task | Laravel | laravel-d |
| --- | --- | --- |
| JSON | `response()->json($data, 201)` | `Response.json(props("a", 1), 201)` |
| Text or HTML | `response($text)` | `Response.text("hi")` or `Response.html("<p>hi</p>")` |
| Redirect | `redirect('/home')` | `Response.redirect("/home")` |
| No content | `response()->noContent()` | `Response.noContent()` |
| A header, a cookie | `->header('X', 'y')`, `->cookie('a', 'b')` | `.header("X", "y")`, `.cookie("a", "b")` |
| Stop with an error | `abort(404, 'Missing')` | `abort(404, "Missing")` |
| Build JSON | `['a' => 1, 'b' => 'x']` | `props("a", 1, "b", "x")` |

## Validation

| Task | Laravel | laravel-d |
| --- | --- | --- |
| Validate | `$request->validate(['email' => 'required\|email'])` | `request.validate(["email": "required\|email"])` |
| Read a validated value | `$data['email']` | `data.get("email")`, `data.getInt("age")`, `data.getBool("terms")` |
| Custom message | `validate($rules, ['email.required' => '...'])` | `request.validate(rules, ["email.required": "..."])` |
| No exception | `Validator::make($input, $rules)->errors()` | `checkInput(json, rules)` returns the errors |
| What a failure does | 422 JSON, or redirect back with errors | the same, and the Inertia `errors` prop gets the first message per field |

Rules: `required nullable string integer numeric boolean accepted email url alpha alpha_num alpha_dash min max between in not_in same confirmed`.

## Middleware, sessions and auth

| Task | Laravel | laravel-d |
| --- | --- | --- |
| Write middleware | `handle($request, $next)` | `Response fn(Request request, Next next)`, and `return next(request);` |
| Add to a group | `$middleware->web(append: [...])` | `stack.web ~= toMiddleware(&fn)` in `Options.middleware` |
| Session value | `session()->put('a', 1)`, `session('a')` | `sessionOf(request).put("a", "1")`, `.get("a")` |
| Flash data | `session()->flash('status', 'Saved')` | `sessionOf(request).flash("status", "Saved")` |
| CSRF token | `csrf_token()` | `sessionOf(request).token()` |
| Log in and out | `Auth::login($user)`, `Auth::logout()` | `Auth.login(request, "42")`, `Auth.logout(request)` |
| Who is logged in | `Auth::check()`, `Auth::id()` | `Auth.check(request)`, `Auth.id(request)` |
| Require a login | `->middleware('auth')` | `requireAuth("/login")` |

## Database

| Task | Laravel | laravel-d |
| --- | --- | --- |
| Connect | `config/database.php` | `new PostgresConnection(app.env.get("DATABASE_URL"))` |
| Start a query | `DB::table('users')` | `db.table("users")` |
| Conditions | `->where('age', '>=', 18)->orWhere(...)` | `.where("age", ">=", "18").orWhere(...)` |
| More conditions | `whereNull`, `whereIn` | `whereNull`, `whereNotNull`, `whereIn` |
| Order, page | `->orderBy('id', 'desc')->limit(10)->offset(20)` | `.orderBy("id", true).limit(10).offset(20)` |
| Read | `->get()`, `->first()`, `->value('name')` | `.get()`, `.first()`, `.value("name")` |
| Count, exist | `->count()`, `->exists()` | `.count()`, `.exists()` |
| Insert | `->insertGetId([...])` | `.insertGetId(["name": "Ada"])` |
| Update, delete | `->update([...])`, `->delete()` | `.update(["name": "Ada"])`, `.del()` (both need a `where`, or `.unrestricted()`) |
| Your own SQL | `DB::select($sql, $bindings)` | `db.query("select ... where id = $1", ["7"])` |
| A transaction | `DB::transaction(fn)` | `db.transaction((PostgresConnection c) { ... })` |
| Is it NULL? | `$row->note === null` | `result.isNull(row, column)` |
| Which error? | `$e->getCode()` | `e.sqlState` on a `PostgresException` |

## Migrations and seeders

| Task | Laravel | laravel-d |
| --- | --- | --- |
| Create a table | `Schema::create('posts', fn)` | `schema.create("posts", (Blueprint table) { ... })` |
| Columns | `id() string() text() integer() boolean() timestamps()` | `id() str() text() integer() boolean() timestamps()` |
| Modifiers | `->nullable()->unique()->index()->default(0)` | `.nullable().unique().index().defaultValue("0")` |
| Undo | `down()` | the second function of `Migration(name, up, down)` |
| Run | `php artisan migrate` | `./app migrate` (`--pretend` prints the SQL) |
| Undo, status | `migrate:rollback`, `migrate:status` | `./app migrate:rollback` (`--step=2`), `migrate:reset`, `migrate:status` |
| Seed | `php artisan db:seed` | `./app db:seed` (`--class=users`) |

## Commands, scheduling and events

| Task | Laravel | laravel-d |
| --- | --- | --- |
| Generate code | `php artisan make:command X` | `./app make:command X`, `make:handler`, `make:event` |
| A command | `class X extends Command` | `final class X : Command` with `name`, `description` and `run(Console console)` |
| Arguments, options | `$this->argument('a')`, `$this->option('b')` | `console.arguments[0]`, `console.option("b")`, `console.hasOption("b")` |
| Print | `$this->info('x')` | `console.line("x")`, `console.info("x")`, `console.table(headers, rows)` |
| Schedule | `$schedule->command('x')->dailyAt('08:00')` | `schedule.command("x").dailyAt("08:00")` |
| Run the schedule | `php artisan schedule:run` | `./app schedule:run` |
| Listen | `Event::listen(Shipped::class, fn)` | `events.listen!Shipped((Shipped event) { ... })` |
| Dispatch | `event(new Shipped($id))` | `app.events.dispatch(new Shipped(id))` |

## Inertia

| Task | Laravel | laravel-d |
| --- | --- | --- |
| Render a page | `Inertia::render('Home', [...])` | `inertia.render(request, "Home", props(...))` (`import inertia = laravel.inertia;`) |
| Shared props | `HandleInertiaRequests::share()` | `InertiaOptions.share`, see `handle_inertia_requests.d` in a new project |
| Validation errors | `$errors` | the `errors` prop, with the first message per field |
| Only on request | `Inertia::optional('users', fn)` | `inertia.optional("users", () => ...)`, in the list after `props(...)` |
| Always sent | `Inertia::always('flash', fn)` | `inertia.always("flash", () => ...)` |
| Load after the page | `Inertia::defer('stats', fn, 'group')` | `inertia.deferred("stats", () => ..., "group")` |
| Partial reloads | `router.reload({ only: ['users'] })` | handled for you: `render` honours `X-Inertia-Partial-Data` and `-Except` for the page they were made on |

## Testing

| Task | Laravel | laravel-d |
| --- | --- | --- |
| A test | `public function test_x()` | a `unittest { }` block |
| Make a request | `$this->get('/')`, `postJson(...)` | `client.get("/")`, `client.postJson("/api/x", props(...))` |
| Assert | `assertOk() assertStatus(201) assertSee() assertJson() assertRedirect()` | the same names, plus `assertInertia("Page")`, `assertProp(...)`, `assertMissingProp(...)` and `assertDeferred(...)` |
| An Inertia visit | a request with the `X-Inertia` header | `client.visit("/users")`, and `client.reload("/users", "Users/Index", ["stats"])` for a partial reload |
| The client | the test case itself | `new TestClient(createTestApplication(options()))`, which keeps cookies and the CSRF token |

## Configuration

| Task | Laravel | laravel-d |
| --- | --- | --- |
| An env value | `env('APP_URL', 'x')` | `app.env.get("APP_URL", "x")`, `getBool`, `getInt` |
| Settings | `config('app.name')` | `app.config.name`, `.environment`, `.isDebug`, `.url` |
| Environment | `app()->environment('local')` | `app.config.isLocal`, `app.config.isTesting` |

## What is different

- **Values are strings.** Query, form and database values are text. Use `getInt`, `to!int` and friends when you need numbers. JSON bodies keep their types.
- **Handlers return a `Response`.** There is no implicit conversion of arrays to JSON. Use `Response.json(props(...))`.
- **Errors are exceptions.** `abort` and `validate` throw, and the application turns them into the right response. You do not need to catch them.
- **No ORM.** You write queries with the builder or plain SQL, and map rows yourself.
- **One database, PostgreSQL.** The client library is loaded when the program runs.
- **The program is the CLI.** `./app list` is `php artisan list`.
- **Names that D reserves.** `delete` is `del`, and `string` columns are `str`.
