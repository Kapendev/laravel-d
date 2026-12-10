# Server

A helper script that serves a folder of static files, such as the built frontend assets in `public`.
It uses some of the arsd libraries and is copied from the [Parin](https://github.com/Kapendev/parin/tree/main/packages/server) server.

## Usage

```sh
dub run laravel-d:server -- [port] [folder]
```

The default port is 8383 and the default folder is `public` (or the current folder if `public` does not exist).
To run the app itself with its router, middleware and sessions, use `dub run` inside a laravel-d project instead.

## Vendored Files

See [VENDORED.md](VENDORED.md).
