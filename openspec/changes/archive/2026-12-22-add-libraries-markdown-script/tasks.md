# Tasks

The change adds `project-libraries/list-libraries.sh` and reconciles the
documentation around the `description` field; `update-libraries.sh`'s scrape behavior
and `docs-mcp-server-libraries.toml` itself stay untouched. The dasel query is fixed in
design.md (Decisions), and the behavioral contracts are in
`specs/project-libraries-listing/spec.md`. Every script added follows the
`shell-scripting` conventions.

## 1. Test harness

- [x] 1.1 `tests/project-libraries/common.sh` gains a `use_script <name>` helper that
  repoints `script_under_test` at `project-libraries/<name>.sh`, with the default left
  at `update-libraries.sh` when the library is sourced, so the two existing test files
  are untouched. The helper is documented in the library's header comment alongside the
  other entry points. Verify: `./tests/run_tests.sh project-libraries` passes with both
  existing test files unmodified.

## 2. The listing script

- [x] 2.1 `project-libraries/list-libraries.sh` is created: a `#!/usr/bin/env bash`
  shebang, the two-part requirements comment listing `dasel` as the only non-preinstalled
  executable and naming the version the listing query relies on, the document's static
  text — the title line and the `No libraries available` fallback — defined as lowercase
  constants at the top of the script per design.md, a `usage()` function handled for
  `-h`/`--help` before any other argument parsing, an optional positional TOML path
  defaulting to `docs-mcp-server-libraries.toml` in the current directory, and the
  `reduce`-based dasel query from design.md assigned to a single quoted variable with a
  comment naming each piece. The title constant is printed before the query's output, and
  the fallback constant is printed in its place when the captured query output is empty.
  A missing or unparseable input file produces an error on stderr and a non-zero exit with
  no document printed. Verify: run
  from the repository root, the script prints the title followed by a `## dasel` and a
  `## jq` section each carrying its description, and exits zero; a TOML declaring no
  `[[libraries]]` table prints the title and `No libraries available`; `--help` prints
  usage and exits zero; a nonexistent path argument exits non-zero with an error naming
  it.
- [x] 2.2 `tests/project-libraries/test_listing.sh` is added, targeting the new script
  through `use_script`. It covers: a multiline description whose lines survive with no
  blank line before the following heading; an entry with no `description` rendering as a
  bare heading; an entry with no `name` contributing no section; `url` and `scrape-args`
  appearing nowhere in the document; an empty inventory yielding the title and the
  `No libraries available` line with a zero exit; and `--help`. Verify:
  `./tests/run_tests.sh project-libraries` passes, and removing the `.trim()` from the
  query makes the multiline test fail.
- [x] 2.3 `project-libraries/SKILL.md` is updated: the procedure for finding a library's
  documentation becomes running `list-libraries.sh` and reading its output rather than
  reading the TOML, and the sentence describing an entry's fields gains `description`.
  The guidance about querying `docs_mcp_server` by name stays here and is not duplicated
  into the generated document. Verify: the command the file documents runs as written
  from the repository root, and the file no longer directs the agent to read
  `docs-mcp-server-libraries.toml`.

## 3. Reconciling the description field

- [x] 3.1 The TOML example and field description in
  `project-libraries/update-libraries.sh`'s `usage()` text are updated to include
  `description`, so the help no longer implies the file carries only `name` and `url`.
  The scrape behavior is unchanged. Verify: `./project-libraries/update-libraries.sh
  --help` shows `description` in the example and its field list, and
  `./tests/run_tests.sh project-libraries` still passes.
- [x] 3.2 The README TODO line `project-libraries: remove descriptions, comments exist`
  is removed, since this change reverses it and git history records the removal. The
  skills list itself is unchanged: no skill is added. Verify: the README lists no TODO
  claiming descriptions were removed, and the skills section still names
  `project-libraries`.

## 4. Integration

- [x] 4.1 The full suite and the real TOML are exercised together. Verify:
  `./tests/run_tests.sh` passes every test of every skill, and
  `./project-libraries/list-libraries.sh` against the repository's own
  `docs-mcp-server-libraries.toml` prints a document whose shape matches
  `specs/project-libraries-listing/spec.md`.

## Workflow follow-up

- Archive the change once the project's review requirements are satisfied.