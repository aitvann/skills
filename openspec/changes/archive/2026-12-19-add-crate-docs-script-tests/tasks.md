# Tasks

The change adds the `tests/` tree only; `docs-mcp-server-crates/update-crate-docs.sh`
and the other skills stay untouched. Mock environment variables, the log
format, and the helper API are specified in design.md (Decisions 1–11); the
behavioral contracts are in `specs/repository-test-harness/spec.md` and
`specs/crate-docs-script-tests/spec.md`. Every script added follows the
`shell-scripting` conventions, with the mocks exempt from the `-h` rule per
design decision 11.

## 1. Mocks

- [x] 1.1 The `docs-mcp-server` mock is created at
  `tests/docs-mcp-server-crates/mocks/bin/docs-mcp-server`: the `list`
  subcommand prints the JSON from `MOCK_DMS_LIST_FILE` (an empty list when
  unset, ignoring `--quiet`); the `scrape` subcommand appends its invocation
  (arguments plus the
  `DOCS_MCP_SCRAPER_SECURITY_FILE_ACCESS_ALLOWED_ROOTS` value) to
  `$MOCK_LOG_DIR/docs-mcp-server.log` and replays the configured outcome —
  `already exists` with exit 1 for libraries named in `MOCK_DMS_SCRAPE_EXISTS`,
  an error with exit 1 for those in `MOCK_DMS_SCRAPE_FAIL`, success otherwise
  (no output when `--quiet` is among the arguments, a short line otherwise).
  The two-part requirements comment is kept. Verify: standalone invocations —
  `list` prints the fixture JSON; a scrape of a library listed in
  `MOCK_DMS_SCRAPE_EXISTS` prints `already exists` and exits 1; a log line
  appears in `$MOCK_LOG_DIR/docs-mcp-server.log` carrying the arguments and
  the allowed-roots value.
- [x] 1.2 The `du` mock is created at `tests/docs-mcp-server-crates/mocks/bin/du`:
  `du -sk <dir>` prints the KiB value mapped to `<dir>` in
  `MOCK_DU_SIZES_FILE` (lines of `<abs-path> <kib>`), and exits non-zero with
  an error naming the directory when the directory is absent from the mapping.
  The invocation is logged to `$MOCK_LOG_DIR/du.log`. Verify: a declared
  directory prints its declared KiB value; an undeclared directory exits
  non-zero naming it.
- [x] 1.3 The `cargo` and `rustc` mocks are created at
  `tests/docs-mcp-server-crates/mocks/bin/cargo` and `.../rustc`: cargo logs
  its arguments to `$MOCK_LOG_DIR/cargo.log` and exits 0; rustc prints the
  path in `MOCK_RUSTC_SYSROOT` for `--print sysroot`, or nothing when the
  variable is unset. Verify: `cargo doc --workspace` logs the arguments and
  exits 0; `rustc --print sysroot` prints the fixture path, and nothing with
  the variable unset.

## 2. Helper library

- [x] 2.1 `tests/docs-mcp-server-crates/common.sh` is created, computing its
  own paths from `BASH_SOURCE` (skill directory, mocks bin, script under test)
  and providing: workspace setup (mktemp workspace with a `flake.nix` marker,
  mocks bin prepended to PATH, `MOCK_LOG_DIR`, unset `CARGO_TARGET_DIR`,
  `RUST_DOCS_DIR`, `SCRAPE_RATE_KB_PER_S`, teardown trap); `add_crate <name>
  <version> [kib]` (fixture `index.html` with the version span plus a declared
  du size); `set_indexed <lib> <version> <status>`; `set_scrape_behavior <lib>
  <ok|exists|fail>`; std fixture registration (plain and symlink-farm
  variants, with declared du size); `run_script <args...>` capturing stdout,
  stderr, and exit code into globals; the assertion helpers
  (`assert_contains`, `assert_not_contains`, `assert_eq`, `assert_log_contains`,
  `assert_exit`). Verify: shellcheck reports no findings, and a scratch script
  that sources the helper, sets up a workspace, adds one crate, and runs
  `run_script --help` captures the usage text and exit code 0.

## 3. Verbosity coverage

- [x] 3.1 `tests/docs-mcp-server-crates/test_verbosity.sh` is created,
  covering the levels none, `-v`, `-vv`, `-vvv`, and the cumulative
  `--verbose` form over a mix of fresh and already-indexed crates: level-0
  silence for indexed crates (no output, not even the `[<n>/<total>] ` prefix);
  `Scraping` lines and every-crate reporting at `-v`; captured command output
  at `-vv`; `--quiet` reaching cargo and docs-mcp-server at levels 0–1, no
  verbosity argument at level 2, `--verbose` at level 3 (asserted from the mock
  logs); and the failed-status rescrape line with `--replace` on the scrape
  invocation. Verify: the test runs green when executed directly, and every
  scenario of the `Verbosity coverage` requirement has a matching assertion.

## 4. Standard library coverage

- [x] 4.1 `tests/docs-mcp-server-crates/test_std.sh` is created, covering:
  the `RUST_DOCS_DIR` scrape (std scraped last, no count prefix, allowed-roots
  equal to the std directory); the symlink-farm fixture (the resolved directory
  appears in the scrape URL and the allowed-roots value in the mock log); the
  `rustc` sysroot branch via `MOCK_RUSTC_SYSROOT`; the warning when
  `RUST_DOCS_DIR` has no `std/index.html`; and the skip behavior when the docs
  cannot be located (note at `-v`, silence at level 0, no std scrape logged).
  Verify: the test runs green when executed directly.

## 5. `--only` coverage

- [x] 5.1 `tests/docs-mcp-server-crates/test_only_flag.sh` is created,
  covering: only the listed crates scraped over a workspace holding a third
  crate directory; whitespace trimming in the list; the warning for a requested
  crate without a doc directory; and `std` indexed only when listed. Verify:
  the test runs green when executed directly.

## 6. Work estimation coverage

- [x] 6.1 `tests/docs-mcp-server-crates/test_total_size.sh` is created,
  covering: the exact `Crates total: <n>, total size: <size>, estimated time:
  ~<duration>` line computed from fixture sizes; std counted in the total size
  and estimated time but not in the crate count; already-indexed crates
  contributing ~1 second instead of size divided by the rate; and the
  `SCRAPE_RATE_KB_PER_S` override with its validation error for a non-positive
  or non-integer value. Verify: the test runs green when executed directly.

## 7. Guard coverage

- [x] 7.1 `tests/docs-mcp-server-crates/test_guards.sh` is created, covering:
  refusal when `CARGO_TARGET_DIR` is set (error naming the value, non-zero
  exit) and rejection of an unknown flag before the `--` delimiter (error,
  non-zero exit). Verify: the test runs green when executed directly.

## 8. Runners, integration, documentation

- [x] 8.1 `tests/run_tests.sh` is created as the only runner: it discovers
  `tests/*/test_*.sh` and runs each as a subprocess, running every test without
  arguments, the tests of one named skill when a skill name is given, and a
  single named test — with or without the `test_` prefix and the `.sh` suffix —
  when a test name is given; prints PASS/FAIL per test with the captured output
  of failures; supports `-h`/`--help`; and exits non-zero on any failure. No
  per-skill runner exists, so a skill contributes its tests and helpers and
  nothing else. Verify: an unargumented run reports the five tests as PASS;
  `run_tests.sh verbosity`, `run_tests.sh docs-mcp-server-crates` and
  `run_tests.sh docs-mcp-server-crates verbosity` each execute the expected
  subset; an unknown skill or test name exits non-zero with an error; a
  temporarily broken assertion makes the run exit non-zero.
- [x] 8.2 The `jq` dependency check lives in `tests/docs-mcp-server-crates/
  common.sh` rather than in the runner, so the runner stays free of any one
  suite's dependencies. Verify: a test run with a PATH lacking `jq` reports the
  missing dependency and exits non-zero instead of failing every assertion.
- [x] 8.3 Integration check: `tests/run_tests.sh` passes end to end;
  shellcheck reports no findings for every script under `tests/`; and
  `git status` shows additions only under `tests/` and `AGENTS.md` (the script
  under test and the other skills are unmodified).
- [x] 8.4 The `AGENTS.md` Memory section gains a subsection recording how the
  suite is run (`tests/run_tests.sh` from the repository root, or a single skill
  or test), bound to the repository rather than the host. Verify: the subsection
  exists and the commands it names run green.