# Proposal

## Why

`project-libraries/SKILL.md` sends an agent to read `docs-mcp-server-libraries.toml`
directly. That file is machine configuration: an array of tables carrying `url` and
optional `scrape-args` that exist for `update-libraries.sh` and mean nothing to an agent
choosing which library to query. Reading it costs context on syntax the agent must then
discard, and it hides the one field that actually helps the choice — `description`, which
was dropped from the file in `885c577` because dasel's `plain` writer could not carry a
multiline value through a line-oriented intermediate.

## What Changes

- Add `project-libraries/list-libraries.sh`: reads the libraries TOML and prints a
  markdown document to stdout — a title plus one `## <name>` section per library, each
  followed by its `description`. Nothing is written to disk.
- Render with dasel alone. The document is built inside a single dasel query as one
  scalar string, so multiline descriptions survive without an escaping round-trip and no
  second dependency (`jq`) is introduced, as `AGENTS.md` requires when dasel is already
  mandatory for TOML input.
- Bring `description` back into the documented TOML shape, reversing `885c577`, and
  reconcile the places that still assert it is gone: `project-libraries/SKILL.md`, the
  TOML example in `update-libraries.sh --help`, and the README TODO line "remove
  descriptions, comments exist".
- Point `project-libraries/SKILL.md` at the script instead of at the raw TOML: the agent
  runs the script and reads its output.
- Generalize `tests/project-libraries/common.sh`, which hardcodes `script_under_test` to
  `update-libraries.sh`, so a second script can be tested, and add a test file covering
  multiline descriptions, a missing `description`, and an empty inventory.

Not in scope: the generated document carries no usage guidance. Explaining how to query
`docs_mcp_server` stays in `SKILL.md`, so the two never drift into competing copies of
the same instructions. `url` is likewise absent: an agent learns a library is unindexed
when its query fails.

## Capabilities

### New Capabilities

- `project-libraries-listing`: the markdown listing of the project's third-party
  libraries — what `list-libraries.sh` prints, how the TOML's `description` field maps
  into it, and the coverage its test file must provide.

### Modified Capabilities

None. `repository-test-harness` governs the `tests/` layout, the runner, isolation and
the mock mechanism; none of its requirements change. `tests/project-libraries/common.sh`
gaining a second target is suite-local, and the crates capabilities describe a different
script.

## Impact

- New script: `project-libraries/list-libraries.sh` (bash, dasel, `-h`/`--help` per
  `shell-scripting/SKILL.md`).
- Modified: `project-libraries/SKILL.md`, `project-libraries/update-libraries.sh`
  (help text only), `README.md` (TODO reconciliation),
  `tests/project-libraries/common.sh`, and a new
  `tests/project-libraries/test_*.sh`.
- `docs-mcp-server-libraries.toml` itself is unchanged; it already carries `description`
  on both entries.
- No change to the document store, to `update-libraries.sh`'s scrape behavior, or to the
  test runner.