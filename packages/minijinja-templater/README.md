# minijinja-templater

A small [MiniJinja](https://github.com/mitsuhiko/minijinja) renderer that adds a
`shell` template function.

```
minijinja-templater [--strict] [--output PATH] TEMPLATE [DATA_JSON]
```

- `TEMPLATE`: template file to render.
- `DATA_JSON`: optional JSON file used as the template context.
- `--strict`: fail when the template references undefined variables.
- `--output`: write to a file instead of stdout.

Rendered output always ends with a newline (MiniJinja drops the template's own
trailing newline, and the renderer adds exactly one back).

## `shell` function

`{{ shell("command") }}` runs `command` through `sh -c` and inlines its stdout.
Trailing newlines are stripped, like shell command substitution. Rendering fails
when the command exits with a non-zero status; the error includes its stderr.

This is useful to embed the output of tools directly into generated docs, for
instance their `--help` page:

````jinja
## `mytool --help`

```text
{{ shell("mytool --help") }}
```
````

Commands run in the same environment as the renderer, so at Nix build time the
relevant tool must be available on `PATH` (e.g. as a `nativeBuildInput`).
