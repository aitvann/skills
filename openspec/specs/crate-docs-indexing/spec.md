# crate-docs-indexing Specification

## Purpose

Defines the behavior of `docs-mcp-server-crates/update-crate-docs.sh`: it
builds Rust crate documentation as HTML with stable `cargo doc`, discovers the
per-crate doc directories, and indexes each crate into the `docs-mcp-server`
store under the `cargo_crates__<crate>` name.

## Requirements

### Requirement: Project root resolution

The script SHALL resolve the project root by walking up from the current
working directory, looking for `flake.nix`, `shell.nix`, `Cargo.toml`, or
`.git` in each directory, and SHALL fall back to the current directory if no
marker is found before the filesystem root.

#### Scenario: Marker found in an ancestor

- **WHEN** the script is run from a subdirectory of a project and an ancestor
  directory contains one of the markers
- **THEN** that ancestor directory is used as the project root for all
  subsequent paths

#### Scenario: No marker found

- **WHEN** no ancestor directory contains any marker before `/` is reached
- **THEN** the current working directory is used as the project root

### Requirement: CARGO_TARGET_DIR guard

If `CARGO_TARGET_DIR` is set, the script SHALL refuse to run: it SHALL print
an error naming the current value and exit non-zero, because both the build
step and the scrape step rely on the fixed `<root>/target/doc/` path.

#### Scenario: CARGO_TARGET_DIR is set

- **WHEN** the script starts with `CARGO_TARGET_DIR` set to any value
- **THEN** an error message is printed to stderr and the script exits
  non-zero before building or scraping

#### Scenario: CARGO_TARGET_DIR is unset

- **WHEN** the script starts with `CARGO_TARGET_DIR` unset
- **THEN** the script continues with `<root>/target/doc` as the docs path

### Requirement: HTML documentation build

Unless `--skip-build` is given, the script SHALL run
`cargo doc --workspace --all-features --document-private-items` from the
project root on the default stable toolchain, with the verbosity arguments
applied. Nightly-only flags (`-Zunstable-options`,
`--output-format json`) and toolchain environment detection (nix/rustup
branching, nightly installation) SHALL NOT be used.

#### Scenario: Normal build

- **WHEN** the script runs without `--skip-build`
- **THEN** `cargo doc --workspace --all-features --document-private-items`
  (plus verbosity arguments) is executed from the project root with the
  default toolchain, producing an HTML tree under `<root>/target/doc/`

#### Scenario: Build skipped

- **WHEN** the script is invoked with `--skip-build`
- **THEN** no `cargo` invocation is made and whatever HTML directories
  already exist under `<root>/target/doc/` are indexed

#### Scenario: Docs directory missing

- **WHEN** `<root>/target/doc/` does not exist before the build or the scrape
  step
- **THEN** the script creates it before proceeding

### Requirement: Crate directory discovery

A crate SHALL be identified as a level-1 directory directly under
`<root>/target/doc/` that contains an `index.html` file. Level-1 entries that
are not such directories SHALL NOT be treated as crates: this includes the
rustdoc housekeeping directories (`trait.impl`, `type.impl`, `search.index`,
`static.files`, `src`) and any legacy level-1 `.json` files.

#### Scenario: Crate directory present

- **WHEN** `<root>/target/doc/<crate>/index.html` exists
- **THEN** `<crate>` is included in the crate list

#### Scenario: Housekeeping directories excluded

- **WHEN** `<root>/target/doc/` contains `trait.impl/`, `type.impl/`,
  `search.index/`, `static.files/`, or `src/` (none of which contains an
  `index.html` at its top level)
- **THEN** none of them appears in the crate list

#### Scenario: Legacy JSON files ignored

- **WHEN** a level-1 `<crate>.json` file from a previous JSON-based run
  exists next to the HTML directories
- **THEN** it is not treated as a crate and does not appear in the crate list

### Requirement: Version extraction

The crate version SHALL be read from the `<span class="version">…</span>`
element in the crate's `index.html`; the span contains the version only (for
example `1.48.0`). If no such span can be found, the script SHALL print an
error for that crate, skip it, and continue with the remaining crates.

#### Scenario: Version span present

- **WHEN** the crate's `index.html` contains
  `<span class="version">1.48.0</span>`
- **THEN** `1.48.0` is used as the crate's version for the scrape invocation
  and all progress output

#### Scenario: Version span missing

- **WHEN** the crate's `index.html` contains no `<span class="version">`
  element
- **THEN** an error is printed, the crate is skipped, and the remaining
  crates are still processed

### Requirement: Per-crate scrape

For each crate, the script SHALL run
`docs-mcp-server scrape cargo_crates__<crate> file://<root>/target/doc/<crate>
--version <version>` with the verbosity arguments, the flags given after
`--`, and `--exclude-pattern '/^$/'`, with the environment variable
`DOCS_MCP_SCRAPER_SECURITY_FILE_ACCESS_ALLOWED_ROOTS` set to
`<root>/target/doc`.

#### Scenario: Exclude pattern always present

- **WHEN** the script builds any scrape invocation
- **THEN** the invocation includes `--exclude-pattern '/^$/'`, because the
  tool's default exclude pattern `**/target/**` matches every page under
  `target/doc/` and would yield a 0-page scrape

#### Scenario: Successful scrape

- **WHEN** the scrape invocation for a crate exits 0
- **THEN** the script prints
  `Scraped <crate>:<version> (<size>), took <duration>` for that crate,
  `<duration>` being the wall-clock time the scrape invocation took, and
  moves on to the next one

#### Scenario: Scrape reports already exists

- **WHEN** the scrape invocation fails and its output contains
  "already exists"
- **THEN** the failure is treated as success and no error is printed; the
  crate is reported as `Scraped <crate>:<version> (<size>), took <duration>`
  at verbosity 1 and above, and produces no output at all at verbosity 0

#### Scenario: Scrape fails for another reason

- **WHEN** the scrape invocation fails with output that does not contain
  "already exists"
- **THEN** the scrape output is printed to stderr, an
  `Error: failed to scrape <crate>` line is printed, and the script continues
  with the remaining crates

#### Scenario: One failure does not abort the run

- **WHEN** a scrape fails for a crate
- **THEN** every later crate in the list is still processed

### Requirement: Standard library location

The rust-docs HTML directory (the directory containing `std/`, `core/`,
`alloc/`, …) SHALL be located from `$RUST_DOCS_DIR` when that variable is set,
and otherwise from `<sysroot>/share/doc/rust/html`, where `<sysroot>` is the
output of `rustc --print sysroot`. The located `std` directory SHALL then be
resolved through its symlinks, by resolving the `index.html` of the tree, so
that the directory handed to the scraper is the one the documents really live
in: a toolchain may expose the docs through a symlink farm, and the scraper
matches the allowed roots against the resolved path. A tree that holds no
symlinks SHALL resolve to itself.

#### Scenario: Located via rustc

- **WHEN** `RUST_DOCS_DIR` is unset and
  `$(rustc --print sysroot)/share/doc/rust/html/std/index.html` exists
- **THEN** `std` is indexed from that directory

#### Scenario: Located via RUST_DOCS_DIR

- **WHEN** `RUST_DOCS_DIR` is set to a directory containing `std/index.html`
- **THEN** `std` is indexed from that directory

#### Scenario: Symlink farm

- **WHEN** the located `std` directory holds symlinks into another directory
  (a toolchain exposing the rust-docs through a symlink farm)
- **THEN** `std` is indexed from the directory the symlinks resolve to, and
  that directory is the one the scraper is allowed to access

#### Scenario: Not located

- **WHEN** neither `RUST_DOCS_DIR` nor the rustc sysroot yields a
  `std/index.html`
- **THEN** a note is printed at verbosity 1 and above, and the run completes
  without indexing `std`

### Requirement: Standard library indexing

The script SHALL index the Rust standard library under the library name
`cargo_crates__std` from the located and resolved `std` directory. The `std`
version SHALL be read from the version span in `std/index.html`. The scrape
SHALL mirror the per-crate scrape, with
`DOCS_MCP_SCRAPER_SECURITY_FILE_ACCESS_ALLOWED_ROOTS` set to that resolved
`std` directory; the already-exists and failed-status rescrape rules SHALL
apply. With `--only`, `std` is indexed only when listed.

#### Scenario: Gated by --only

- **WHEN** `--only` is given without `std` among the listed names
- **THEN** `std` is not indexed and no "std docs not found" note is printed

### Requirement: Work estimation

Before the scrape loop, the script SHALL query
`docs-mcp-server list --output json --quiet --no-logo`, build an O(1)
membership set of indexed `<name>:<version>` pairs from it, measure each
crate directory's size in KiB with `du -sk`, and print a single summary line
of the form
`Crates total: <n>, total size: <human-readable>, estimated time: ~<duration>`.
When `std` is indexed, its directory SHALL be measured as well and added to
the total size and to the estimated time; the reported count SHALL remain the
number of crate directories, since it is the denominator of the
`[<n>/<total>]` prefixes and `std` carries no prefix.

#### Scenario: Summary line printed

- **WHEN** the script starts the scrape phase
- **THEN** exactly one summary line reporting the crate count, the total size
  (human-readable, e.g. `1.2 GB`), and the estimated duration (e.g.
  `1h 23m 45s`) is printed before the first per-crate line

#### Scenario: Standard library part of the estimate

- **WHEN** `std` is indexed
- **THEN** the total size includes the `std` directory and the estimated time
  accounts for it, an already-indexed `std` contributing 1 second like an
  already-indexed crate

#### Scenario: Per-crate estimate

- **WHEN** the estimated time is computed
- **THEN** each already-indexed crate (its `cargo_crates__<crate>:<version>`
  pair present in the indexed set) contributes 1 second, and every other
  crate contributes `size_KiB / SCRAPE_RATE_KB_PER_S` seconds, where
  `SCRAPE_RATE_KB_PER_S` defaults to 20 and can be overridden from the
  environment (a non-positive-integer value is rejected with an error)

#### Scenario: docs-mcp-server list unavailable

- **WHEN** `docs-mcp-server list` fails or returns no output
- **THEN** the indexed set is empty and every crate is estimated with its
  size-based duration; the script does not abort

### Requirement: Progress output and verbosity

The script SHALL print `[<n>/<total>] ` (trailing space, no newline) before a
crate and `Scraped <crate>:<version> (<size>), took <duration>` for it. At
verbosity 0 only newly-scraped crates are reported: a crate whose scrape
reports "already exists" (its `cargo_crates__<crate>:<version>` pair is
already indexed) produces no output at all. At verbosity 1 and above every
crate is reported, whether newly scraped or already indexed. The `-v`, `-vv`,
`-vvv`, and `--verbose` forms SHALL be repeatable and cumulative.

#### Scenario: Default verbosity

- **WHEN** the script runs without any verbosity flag
- **THEN** only the summary line and a `[<n>/<total>] Scraped …` line for
each newly-scraped crate are printed; a crate that is already indexed prints
nothing, and `cargo doc` and every scrape invocation receive `--quiet`

#### Scenario: Verbose run

- **WHEN** the script runs with `-v`
- **THEN** every crate is reported, and a `Scraping <crate>:<version> (<size>)`
  line is printed before each scrape, in addition to the `Scraped …` lines

#### Scenario: Very verbose run

- **WHEN** the script runs with `-vv`
- **THEN** the normal (non-quiet) output of `cargo doc` and of each scrape
  invocation is shown

#### Scenario: Debug run

- **WHEN** the script runs with `-vvv`
- **THEN** `cargo doc` and every scrape invocation receive `--verbose`

### Requirement: Flag forwarding

Everything after a `--` delimiter SHALL be passed verbatim as extra arguments
to every `docs-mcp-server scrape` invocation. Script flags SHALL be accepted
only before the `--` delimiter, and an unknown flag before it SHALL be an
error.

#### Scenario: Flags after --

- **WHEN** the script is invoked as
  `update-crate-docs.sh --skip-build -v -- --max-pages 10`
- **THEN** every scrape invocation receives `--max-pages 10` as additional
  arguments

#### Scenario: Unknown script flag

- **WHEN** an unrecognized flag appears before `--`
- **THEN** an `Error: unknown flag` message is printed and the script exits
  non-zero

### Requirement: Script documentation consistency

The top-of-file requirements comment SHALL follow the two-part format
required by `CONTRIBUTING.md` and SHALL list exactly the commands the script
actually uses: `du` and `realpath` in the preinstalled part, and `jq`,
`cargo`, `rustc`, and `docs-mcp-server` in the installed part. The `usage()`
text SHALL describe the HTML flow (crate directories under
`<root>/target/doc/`, version from `index.html`), the `std` indexing and
`RUST_DOCS_DIR` override, and SHALL NOT mention nightly toolchains or JSON
output.

#### Scenario: Requirements header matches the script

- **WHEN** the script is read after the change
- **THEN** its requirements header lists `du`, `realpath`, `jq`, `cargo`,
  `rustc`, and `docs-mcp-server` (in the two prescribed parts) and lists no
  other external command

#### Scenario: Usage text matches the behavior

- **WHEN** `update-crate-docs.sh --help` is run
- **THEN** the printed usage describes indexing HTML crate directories, the
  standard library (`std`) indexing, and the `RUST_DOCS_DIR` override, contains
  no reference to `--output-format json`, `-Z`, nightly, nix, or rustup, and
  documents `--skip-build`, `--`, and the verbosity flags
