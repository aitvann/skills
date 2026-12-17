# Proposal

## Why

`docs-mcp-server-crates/update-crate-docs.sh` currently depends on nightly-only
`cargo doc -Zunstable-options --output-format json` and on fragile toolchain
environment detection (nix devshell vs rustup, plus a GNU `stat` dependency for
size estimation). Stable Rust emits HTML documentation with plain `cargo doc`,
and `docs-mcp-server` can scrape HTML directly, so the pipeline can drop the
nightly requirement, the environment detection, and the JSON intermediate
format in favor of a single stable command.

## What Changes

- **BREAKING** (internal tooling; the skill is not in production, so no migration
  handling is required): the script indexes HTML from
  `<root>/target/doc/<crate>/` instead of JSON from
  `<root>/target/doc/<crate>.json`.
- The build step becomes `cargo doc --workspace --all-features
  --document-private-items` run from the project root on the default stable
  toolchain. The `-Zunstable-options` / `--output-format json` flags and the
  nix/rustup environment detection (including the `nix develop` and
  `rustup run nightly` branches and the nightly toolchain install) are removed.
- A crate is identified as a level-1 directory under `<root>/target/doc/` that
  contains an `index.html` file. Housekeeping directories (`trait.impl`,
  `type.impl`, `search.index`, `static.files`, `src`) and legacy level-1
  `.json` files are not crates.
- The crate version is read from the `<span class="version">…</span>` element
  in the crate's `index.html` (the span contains the version only, e.g.
  `1.48.0`), replacing `jq .crate_version` on the JSON file.
- Per-crate size for the estimate is measured with `du -sk` (KiB, disk usage)
  instead of `stat -c %s` on a single file; `stat` is removed from the script's
  requirements and `du` (coreutils, preinstalled) is added.
- Every `docs-mcp-server scrape` invocation gains `--exclude-pattern '/^$/'`.
  This is mandatory: the tool's default exclude pattern `**/target/**` matches
  every page under `target/doc/` and yields a 0-page scrape (verified).
- The scrape target URL becomes `file://<root>/target/doc/<crate>` (the
  directory), with `DOCS_MCP_SCRAPER_SECURITY_FILE_ACCESS_ALLOWED_ROOTS` set to
  `<root>/target/doc` as before.
- The script's requirements header and `usage()` text are updated to describe
  the HTML flow; the requirements header keeps the two-part format required by
  `CONTRIBUTING.md`.

Explicitly out of scope (deferred per user decision):

- Indexing `src/` source-code pages.
- Indexing `trait.impl/` / `type.impl/` implementors data (verified near-empty
  on local pages; the only rendering path, HTTP + Playwright, brings duplicate
  pages and an ephemeral server for sparse data).
- Re-tuning the estimate rate constant (`SCRAPE_RATE_KB_PER_S=8`) — the
  constant is kept; only the size unit feeding it changes (bytes → KiB).
- Updating `AGENT_MEMORY.md` (its testing procedure remains valid; its note
  that "every crate is already indexed" is stale but deferred).
- Migrating or replacing existing JSON-based store entries.

## Capabilities

### New Capabilities

- `crate-docs-indexing`: the end-to-end behavior of
  `docs-mcp-server-crates/update-crate-docs.sh` — resolving the project root,
  building Rust crate documentation, discovering crate doc directories,
  extracting versions, estimating work, and indexing each crate into the
  `docs-mcp-server` store.

### Modified Capabilities

(none — no main specs exist yet; all requirements are added by this change)

## Impact

- `docs-mcp-server-crates/update-crate-docs.sh` — build, discovery, version,
  size, and scrape sections rewritten; argument parsing, flag forwarding,
  verbosity handling, the `CARGO_TARGET_DIR` guard, root resolution, and the
  "already indexed → success" semantics are preserved.
- `docs-mcp-server` store: entries keep the `cargo_crates__<crate>` naming;
  content is sourced from HTML pages instead of JSON. Existing JSON-sourced
  entries are left untouched.
- `docs-mcp-server-crates/SKILL.md` — no change required (it only references
  running the script and the `Scraped <crate>:<version>` output line, both of
  which are preserved).
- `AGENT_MEMORY.md` — unchanged in this change.
