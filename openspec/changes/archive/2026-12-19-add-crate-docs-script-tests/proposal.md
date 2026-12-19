# Proposal

## Why

The repository has no tests. `docs-mcp-server-crates/update-crate-docs.sh` has
grown to roughly 470 lines with many interacting behaviors — four verbosity
levels, `std` location and symlink resolution, `--only` filtering, work
estimation — and its only verification path is a manual run against the real
`docs-mcp-server`. That path is slow, inefficient, and dangerous: a mistaken
run can corrupt the working documentation database. Mock-based tests make every
behavior verifiable quickly, deterministically, and without touching the real
store.

## What Changes

- A `tests/` tree is added at the repository root:
  - `tests/run_tests.sh` — the single runner for the whole repository: it
    discovers `tests/*/test_*.sh` and runs every test, the tests of one named
    skill, or one named test;
  - `tests/docs-mcp-server-crates/` — the first suite: a shared helper library
    (fixtures, assertions, run glue) and mock executables. Test files are named
    `test_*.sh` so they stay distinguishable from helper scripts. A skill needs
    no runner of its own: the repository runner discovers its tests.
- The script's external commands (`docs-mcp-server`, `du`, `cargo`, `rustc`)
  are replaced by mocks through a PATH prepend. Every mock logs its invocations
  (arguments and the relevant environment variables) so tests assert against
  the log, and is configured through environment variables set by the test.
  Mocks stay deliberately minimal: they record invocations and replay a
  configured outcome; they never reimplement the real tools.
- The first suite covers `update-crate-docs.sh`:
  - every verbosity level (none, `-v`, `-vv`, `-vvv`, plus the cumulative
    `--verbose` form), including the already-indexed silence at level 0 and
    the failed-status rescrape line;
  - `std` indexing: `RUST_DOCS_DIR`, the `rustc` sysroot branch, symlink-farm
    resolution, and the skip behavior when the docs cannot be located;
  - the `--only` flag: crate filtering, whitespace trimming, the missing-crate
    warning, and `std` inclusion only when listed;
  - the work-estimation summary line: crate count, total size, estimated time,
    `std` counted in size and time but not in the count;
  - two guard behaviors: refusal when `CARGO_TARGET_DIR` is set, and rejection
    of unknown flags.
- `update-crate-docs.sh` and the other skills are not modified. The suite pins
  the behavior defined by the existing `crate-docs-indexing` spec; should a
  test expose a deviation, the deviation is resolved in favor of the spec (or
  reported to the user), never by adjusting the test to match a buggy script.

Out of scope:

- Tests for `project-libraries/update-libraries.sh` — the harness structure
  accommodates that suite later without redesign.
- Any change to the script under test, including the README TODO for parallel
  scraping.

## Capabilities

### New Capabilities

- `repository-test-harness`: the repository-wide test structure — the `tests/`
  layout and the `test_` naming convention, the runner semantics (one runner for
  every skill, selecting all tests, one skill, or one test), test isolation
  (temporary workspaces, cleanup, and the guarantee that the real
  `docs-mcp-server` store and the repository's own `target/` are never touched),
  and the mock mechanism (PATH prepend, invocation logging,
  environment-variable configuration).
- `crate-docs-script-tests`: the first suite — the mock contracts for
  `docs-mcp-server`, `du`, `cargo`, and `rustc`, and the coverage requirements
  for `update-crate-docs.sh` (verbosity, `std`, `--only`, work estimation,
  guards).

### Modified Capabilities

None. The requirements of `crate-docs-indexing` are unchanged; the suite
verifies them.

## Impact

- New files under `tests/` only; no existing script or skill file is modified.
- `AGENTS.md` gains a Memory subsection recording how the suite is run, per
  the repository's convention of keeping accumulated operational knowledge
  current.
- No new runtime dependencies: running the suite requires the same executables
  the script under test already requires (bash, `jq`, coreutils).
- Safety: the suite never invokes the real `docs-mcp-server`. Tests run the
  script inside a temporary workspace with the mock directory prepended to
  PATH, and assert against the mock logs, which double as proof that the mocks
  (not the real tools) served every call.