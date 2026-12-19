# crate-docs-script-tests Specification

## Purpose

Defines the mock contracts and the coverage requirements of the test suite for
`docs-mcp-server-crates/update-crate-docs.sh`, so the script's behavior can be
verified without the real `docs-mcp-server`, `cargo`, `rustc`, or `du`.

## Requirements

### Requirement: docs-mcp-server mock contract
The `docs-mcp-server` mock SHALL serve the two subcommands the script uses:
`list --output json --quiet --no-logo` prints the indexed-libraries JSON from a
fixture file (an empty list by default), and `scrape` logs the invocation and
then replays the configured outcome — success, "already exists" with a non-zero
exit, or error with a non-zero exit — selected per library through environment
variables.

#### Scenario: Empty store by default
- **WHEN** a test runs the script without configuring the `list` fixture
- **THEN** the mock prints an empty library list and every crate is treated as
  not indexed

#### Scenario: Already-indexed library
- **WHEN** a test configures a library as already indexed and the script
  scrapes it
- **THEN** the mock prints "already exists" and exits non-zero

### Requirement: du mock contract
The `du` mock SHALL answer `du -sk <dir>` with the size from a fixture mapping
of directory paths to KiB values, and SHALL fail with an error naming the
directory when the directory is not in the mapping.

#### Scenario: Declared size
- **WHEN** the script measures a directory declared in the fixture
- **THEN** the mock prints the declared KiB value

#### Scenario: Undeclared directory
- **WHEN** the script measures a directory absent from the fixture
- **THEN** the mock exits non-zero with an error naming the directory, and the
  script's run fails loudly

### Requirement: cargo mock contract
The `cargo` mock SHALL log its arguments and exit zero without building
anything; the crate fixture directories are pre-created by the test.

#### Scenario: Build step is a no-op
- **WHEN** the script runs the build step without `--skip-build`
- **THEN** the cargo mock logs the `doc` invocation with its arguments and
  exits zero

### Requirement: rustc mock contract
The `rustc` mock SHALL print a fixture sysroot path for `--print sysroot`, or
print nothing when configured to simulate a toolchain without documentation.

#### Scenario: rustc without docs
- **WHEN** `RUST_DOCS_DIR` is unset and the rustc mock prints nothing
- **THEN** the script skips indexing std

### Requirement: Verbosity coverage
The suite SHALL cover every verbosity level (none, `-v`, `-vv`, `-vvv`, and the
cumulative `--verbose` form), asserting which lines the script prints and which
verbosity arguments reach `cargo` and `docs-mcp-server`.

#### Scenario: Level 0 silence for indexed crates
- **WHEN** the script runs at default verbosity with an already-indexed crate
- **THEN** the crate produces no output at all, not even the `[<n>/<total>] `
  prefix

#### Scenario: Verbosity arguments forwarded
- **WHEN** the script runs at `-vvv`
- **THEN** the mock log shows `--verbose` on every `docs-mcp-server scrape`
  invocation and on the `cargo doc` invocation

#### Scenario: Failed-status rescrape line
- **WHEN** a crate's indexed status is `failed`
- **THEN** the script prints the rescrape line saying why the rescrape happens,
  and the scrape invocation carries `--replace`

### Requirement: std coverage
The suite SHALL cover `std` indexing through `RUST_DOCS_DIR` and through the
`rustc` sysroot branch, the symlink-farm resolution, the warning when
`RUST_DOCS_DIR` has no `std/index.html`, and the skip behavior when the docs
cannot be located.

#### Scenario: Symlink farm resolution
- **WHEN** the fixture `std` tree resolves through symlinks into a separate
  directory
- **THEN** the mock log shows the resolved directory in the scrape URL and in
  the `DOCS_MCP_SCRAPER_SECURITY_FILE_ACCESS_ALLOWED_ROOTS` value

#### Scenario: Skip when not found
- **WHEN** the std docs cannot be located and the script runs at `-v`
- **THEN** a note saying std is skipped is printed, and no std scrape
  invocation is logged

### Requirement: --only coverage
The suite SHALL cover the `--only` flag: only the listed crates are scraped,
surrounding whitespace in the list is trimmed, a requested crate without a doc
directory produces a warning, and `std` is indexed only when listed.

#### Scenario: Unlisted crates ignored
- **WHEN** the script runs with `--only tokio,serde` over a workspace that also
  holds a third crate directory
- **THEN** only tokio and serde are scraped and no warning is printed

#### Scenario: Missing requested crate
- **WHEN** `--only` names a crate that has no doc directory
- **THEN** a warning naming the crate is printed and the run continues

### Requirement: Work estimation coverage
The suite SHALL cover the work-estimation summary line: the exact
`Crates total: <n>, total size: <size>, estimated time: ~<duration>` line
computed from fixture sizes, `std` counted in the total size and estimated time
but not in the crate count, already-indexed crates contributing ~1 second
instead of size divided by the scrape rate, and the `SCRAPE_RATE_KB_PER_S`
override with its validation error.

#### Scenario: std excluded from the count
- **WHEN** std is indexed alongside two crate directories
- **THEN** the summary reports a crate total of 2 while the total size includes
  the std directory

### Requirement: Guard coverage
The suite SHALL cover the script's guards: refusal to run when
`CARGO_TARGET_DIR` is set, and rejection of unknown flags given before the `--`
delimiter.

#### Scenario: CARGO_TARGET_DIR refusal
- **WHEN** the script runs with `CARGO_TARGET_DIR` set
- **THEN** it prints an error naming the current value and exits non-zero

#### Scenario: Unknown flag rejection
- **WHEN** the script runs with an unknown flag before the `--` delimiter
- **THEN** it prints an error and exits non-zero