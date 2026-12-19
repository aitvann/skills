# Design

## Context

See proposal.md — Why. The constraints that shape the approach:

- `docs-mcp-server-crates/update-crate-docs.sh` reaches the outside world
  through exactly five executables: `cargo`, `du`, `rustc`, and
  `docs-mcp-server` (twice: `list` and `scrape`). Everything else it uses
  (`jq`, `awk`, `sed`, `grep`, `realpath`, `dirname`, `basename`) is a stable,
  locally installed tool that stays real.
- The behavior to pin is already specified by the `crate-docs-indexing`
  capability; the suite verifies it, it does not redefine it.
- Every script added to the repository is bound by the `shell-scripting`
  conventions and the `CONTRIBUTING.md` requirements-comment rule.
- The script runs `du -sk "$dir" | awk ...` under `set -euo pipefail`, so a
  failing `du` aborts the run with the mock's stderr visible — a free loud
  failure mechanism.
- The script exits 0 even when an individual scrape fails (`scrape_library ...
  || true`); tests pin this current behavior rather than a hypothetical fix.

## Goals / Non-Goals

**Goals:**

- Deterministic, fast, offline verification of `update-crate-docs.sh`
  behavior, with no real `docs-mcp-server` store involvement.
- A `tests/` structure that a future skill suite (e.g.
  `project-libraries`) can join without redesign.
- Mock invocation logs that double as proof the mocks, not the real tools,
  served every call.

**Non-Goals:**

- No change to `update-crate-docs.sh` or any other skill file.
- No tests for other skills in this change; no CI integration (the repository
  has none).
- No mocking of `jq`, `awk`, `sed`, `grep`, `realpath`, or coreutils.

## Decisions

### 1. Mocks live in `mocks/bin/`, named after the real tools

`tests/docs-mcp-server-crates/mocks/bin/` holds executables named exactly
`cargo`, `du`, `rustc`, `docs-mcp-server`. A test prepends that directory to
PATH; the real tools stay reachable for everything not mocked.

Alternatives considered: per-test symlink farms into a temp bin directory
(more moving parts for no gain); exported bash functions (do not reach the
script's subprocesses reliably). The directory name keeps the fakes from being
mistaken for the real tools, and the runner's `test_*.sh` glob never picks them
up.

### 2. Mocks are configured through environment variables

The test sets env vars; the mock reads them. File-valued configuration (the
`list` JSON, the `du` size map) is passed as a path, so heredocs in the test
write the fixture and the env var points at it:

| env var | mock | meaning |
|---|---|---|
| `MOCK_LOG_DIR` | all | directory for invocation logs |
| `MOCK_DMS_LIST_FILE` | docs-mcp-server | JSON for `list`; default prints `[]` |
| `MOCK_DMS_SCRAPE_EXISTS` | docs-mcp-server | comma-separated libs: print `already exists`, exit 1 |
| `MOCK_DMS_SCRAPE_FAIL` | docs-mcp-server | comma-separated libs: print error, exit 1 |
| `MOCK_DU_SIZES_FILE` | du | lines of `<abs-path> <kib>` |
| `MOCK_RUSTC_SYSROOT` | rustc | path printed for `--print sysroot`; unset prints nothing |

Default scrape outcome is success. The `list` subcommand ignores `--quiet`
(the script needs the JSON regardless); a successful `scrape` prints nothing
when `--quiet` is among its arguments and a short line otherwise, so `-vv` has
command output to show.

Alternative considered: one fixture file per mock holding all configuration —
rejected because env vars keep each test's configuration visible at the call
site.

### 3. Invocation logs are one grep-able line per call

Each mock appends to `$MOCK_LOG_DIR/<tool>.log`: the subcommand and arguments
joined by spaces, plus relevant environment variables inline (notably
`DOCS_MCP_SCRAPER_SECURITY_FILE_ACCESS_ALLOWED_ROOTS` for scrape calls).
Assertions are plain greps.

Limitation accepted: arguments containing spaces would break naive parsing.
Workspace paths come from a `mktemp` template and never contain spaces.
Alternative considered: NUL- or JSON-separated logs — rejected as not
"stupid and simple".

### 4. The `du` mock fails on directories absent from the fixture

Every directory the script measures must be declared in `MOCK_DU_SIZES_FILE`;
an undeclared directory makes the mock exit non-zero with an error naming it,
and `pipefail` aborts the script run visibly. This catches the script measuring
something unexpected (e.g. a wrong std path) instead of silently estimating
with a default. The cost — fixture boilerplate — is absorbed by the helper:
`add_crate` and the std fixture registration declare sizes as part of creating
the fixture.

Alternative considered: a default size for unknown directories — rejected
because a silent default hides exactly the bugs the size tests exist to catch.

### 5. Tests run in a temporary workspace with a root marker

Each test mktemps a workspace (`/tmp/crate-docs-test-XXXXXX`), drops a
`flake.nix` marker in it, and runs the script with the workspace as cwd, so
`find_project_root` resolves to the workspace and the repository's own
`target/` is never in play. The helper unsets `CARGO_TARGET_DIR`,
`RUST_DOCS_DIR`, and `SCRAPE_RATE_KB_PER_S` before every run so the ambient
environment cannot leak into results (the guard test sets
`CARGO_TARGET_DIR` itself). Cleanup is a `trap` on exit.

### 6. The `cargo` mock is a no-op; fixtures are pre-created

Tests create `target/doc/<crate>/index.html` fixtures (version span included)
themselves; the cargo mock only logs its arguments and exits 0. That keeps the
build step's observable surface — the exact `cargo doc` arguments, including
the verbosity argument — assertable from the log without the mock knowing
anything about rustdoc output.

### 7. Both std-location branches are tested, "not found" via an empty rustc

`RUST_DOCS_DIR` drives the main std tests (including a symlink-farm fixture:
`std/index.html` pointing into a separate "store" directory, with the real
`realpath` doing the resolution the script relies on). The `rustc` mock drives
the sysroot branch via `MOCK_RUSTC_SYSROOT`. The "docs not found" case is
simulated with a rustc mock that prints nothing — removing `rustc` from PATH
is not portable, since the real tool may or may not be installed on the host.

### 8. Test inventory

| file | covers |
|---|---|
| `test_verbosity.sh` | levels none/`-v`/`-vv`/`-vvv` and `--verbose`; level-0 silence for indexed crates; `Scraping` lines; captured output at `-vv`; verbosity args reaching cargo and docs-mcp-server; failed-status rescrape line with `--replace` |
| `test_std.sh` | `RUST_DOCS_DIR` scrape (last, no count prefix, allowed-roots = std dir); symlink-farm resolution; rustc sysroot branch; missing `std/index.html` warning; skip note at `-v` / silence at level 0 |
| `test_only_flag.sh` | filtering; whitespace trimming; missing-crate warning; std indexed only when listed |
| `test_total_size.sh` | exact summary line from fixture sizes; std in size/time but not count; indexed crates at ~1s; `SCRAPE_RATE_KB_PER_S` override and validation error |
| `test_guards.sh` | `CARGO_TARGET_DIR` refusal; unknown-flag rejection |

### 9. Helper library API (`common.sh`)

`common.sh` is sourced by every test and computes its own paths from
`BASH_SOURCE`, so tests work from any cwd. It provides: workspace setup with
mock PATH and env hygiene; `add_crate <name> <version> [kib]` (creates the
fixture and declares its du size); `set_indexed <lib> <version> <status>`
(appends to the list JSON); `set_scrape_behavior <lib> <ok|exists|fail>`;
std fixture registration (plain or symlink farm); `run_script <args...>`
(captures stdout, stderr, and exit code into globals); assertion helpers
(`assert_contains`, `assert_not_contains`, `assert_eq`, `assert_log_contains`,
`assert_exit`); and the teardown trap.

### 10. One runner for the whole repository

`tests/run_tests.sh` is the only runner. It discovers `tests/*/test_*.sh` and
runs each test as a subprocess, printing PASS/FAIL per test with the captured
output of failures and exiting non-zero on any failure. It takes an optional
skill and an optional test, so `run_tests.sh`, `run_tests.sh <skill>`,
`run_tests.sh <test>` and `run_tests.sh <skill> <test>` all work; a test name is
accepted with or without the `test_` prefix and the `.sh` suffix. It supports
`-h`/`--help`, since it takes arguments.

A per-skill `tests/<skill>/run_tests.sh` was rejected: it would be a copy of the
same discovery, reporting and exit logic in every skill that grows tests, with
the skill name the only thing varying. The runner derives the skill from the
test's directory instead, which is also what qualifies a test's name in the
report, so a skill contributes its tests by having them and nothing else.

The `jq` check moved into the suite's helper library (`common.sh`) rather than
staying in the runner: the runner is shared by every skill and must not know what
one suite depends on, while the library that uses `jq` is the right place to name
the requirement.

### 11. Mocks carry the requirements comment but are exempt from `-h`

The mocks are shell scripts in the repository, so the two-part requirements
comment is kept for all of them (`CONTRIBUTING.md` is strict about it). The
`-h`/`--help` rule is deliberately not applied to the mocks: their arguments
are the real tools' CLIs, and a help handler would be noise that shadows real
behavior. Runners and tests, which accept arguments of their own, implement
the rule fully. This is the one place the `shell-scripting` conventions are
deviated from, and it is flagged here for review.

## Risks / Trade-offs

- [Mock drift: the real `docs-mcp-server` could word its "already exists"
  message differently] → The script matches the substring `already exists`;
  the mock reproduces exactly that phrase. The real-tool verification
  procedure in `AGENTS.local.md` remains the complement for end-to-end checks.
- [PATH leakage: a missing mock could let a real `docs-mcp-server` run against
  a real store] → The helper sets PATH deterministically with `mocks/bin`
  first, and every test asserts the mock log exists before asserting anything
  else, so a run served by the real tool fails the test loudly.
- [Fixture boilerplate from the strict `du` mock] → Absorbed by `add_crate`
  and the std fixture helper declaring sizes at fixture-creation time.
- [Space-joined log lines break on paths with spaces] → Workspace paths come
  from a `mktemp` template without spaces; the limitation is documented in the
  mock headers.
- [bash version] → The script already requires bash 4+ (associative arrays);
  the tests inherit that constraint and add none.

## Migration Plan

The change is purely additive: rollback is removal of the `tests/` tree and
the `AGENTS.md` Memory subsection. No deployment, no data.