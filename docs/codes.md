# Diagnostic codes

Every Gizzard error and warning starts with a code. A code keeps its meaning across releases.

| Code | Where | What happened |
|---|---|---|
| `GZ101` | compile, warning | An island's component file does not exist. In a Docker build, `assets/` may not be copied yet |
| `GZ102` | compile | A declared type is not a type, or not one that can cross to the browser, or `key:` is not an atom. A payload or a reply holds a form, stream, upload or JS command, or a prop holds a JS command inside a value |
| `GZ103` | compile | A struct type names no fields. Only an Ash resource may be used bare |
| `GZ104` | compile | A field list names a field that does not exist, is not public, or has no fields of its own; or a resource holds itself |
| `GZ105` | compile | A prop or event name has capitals or other characters that attribute names cannot keep, or a prop is `id`, `class` or `ssr`, or a push name is not an atom |
| `GZ106` | compile | An island has a slot, which a later release delivers |
| `GZ107` | render | An island has a stream, form or upload prop, which a later release delivers |
| `GZ108` | compile | `values:` on a type that is not `:string`, `:boolean`, `:integer`, `:float` or `:atom` |
| `GZ109` | compile | An island is declared twice, or its function already exists, or one island declares an event or a push twice |
| `GZ110` | compile | `solid` was given an option other than `from:` and `ssr:`, or `event` one other than `reply:` and `required:` |
| `GZ111` | compile | The payload of an event or a push, or a reply, is not a shape |
| `GZ201` | `mix compile`, `mix gizzard.types --check` | `gizzard.gen.ts` is stale or does not exist, or an island under `test/` has no `assets/solid/` of its own there |
| `GZ202` | `mix compile`, `mix gizzard.types` | Two islands have one name |
| `GZ301` | render, `push_<island>`, `reply_<island>` | A value cannot be sent as its declared type, or a payload has a key or a struct that its shape does not declare (`Gizzard.EncodeError`) |
| `GZ401` | browser | An island's chunk did not load, or took over 5 seconds |
| `GZ402` | browser | The server rendered islands but the hydration script did not run |
| `GZ403` | browser | The server's declarations differ from the ones the browser bundle was built from. The island does not start, or stops updating |
| `GZ404` | browser | An island did not load or did not start |
| `GZ405` | browser, server render | An island's component threw |
| `GZ406` | browser | A prop attribute is not JSON |
| `GZ407` | browser, development | Rows of a list have no key field |
| `GZ408` | browser | The islands could not start |
| `GZ409` | server render | Something that only one of the two builds has was used in the other |
| `GZ501` | test | `Gizzard.Test.island/2` found no such island |
| `GZ502` | test | `Gizzard.Test.island/2` found more than one |
| `GZ503` | `Gizzard.Info.islands/1` | The application could not be loaded |
