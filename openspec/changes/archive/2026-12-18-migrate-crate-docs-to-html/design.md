# Design

## Context

See proposal.md for motivation. The current script
(`docs-mcp-server-crates/update-crate-docs.sh`) is a single bash file:
argument parsing → root resolution → environment detection → `cargo doc`
(nightly, JSON) → size/estimate loop over `*.json` → per-crate
`docs-mcp-server scrape` loop. The parts that stay unchanged are the argument
parser, `find_project_root`, the `CARGO_TARGET_DIR` guard, `mkdir -p
"$docs_path"`, the `format_size`/`format_duration` helpers, the indexed-set
construction from `docs-mcp-server list`, and the scrape-loop control flow
(count prefix, already-exists handling, failure handling). Only the build
command, the discovery glob, the version source, the size source, and the
scrape invocation change — plus the requirements header and `usage()` text.

Facts verified against a real workspace (`~/code/current-location`, 72 crate
directories) and a live `docs-mcp-server` scrape during exploration:

- Stable `cargo doc --workspace --all-features --document-private-items`
  produces `<root>/target/doc/<crate>/index.html` per crate (workspace
  members **and** all their dependencies), plus level-1 housekeeping
  directories: `trait.impl/`, `type.impl/`, `search.index/`, `static.files/`,
  `src/`. None of the housekeeping directories contains a top-level
  `index.html`.
- Each crate `index.html` contains exactly one
  `<span class="version">X</span>` where `X` is the bare version (e.g.
  `1.48.0` for tokio, `1.0.228` for serde).
- `docs-mcp-server scrape <name> file://<dir>` with cheerio (the default
  engine) indexes the HTML tree fine: a test scrape of the `tokio` directory
  produced 348 pages, 244 of them indexed.
- The scrape's default exclude pattern is `**/target/**`; any
  `--exclude-pattern` given by the caller **replaces** the defaults, so the
  script must always pass one. `--exclude-pattern '/^$/'` matches nothing and
  was verified to yield a full scrape.
- `DOCS_MCP_SCRAPER_SECURITY_FILE_ACCESS_ALLOWED_ROOTS=<root>/target/doc`
  remains the required env var for `file://` access (the crate URL is
  `file://<root>/target/doc/<crate>`, under that root).

## Goals / Non-Goals

**Goals:**

- The script works with any stable Rust toolchain and no environment
  detection.
- The scrape input is the HTML directory itself; no intermediate format.
- All existing CLI behavior (flags, verbosity, progress lines,
  already-indexed semantics, failure handling) is preserved.

**Non-Goals:**

- No migration or replacement of existing JSON-sourced store entries (the
  skill is not in production; `--replace` support is deferred).
- No indexing of `src/`, `trait.impl/`, or `type.impl/` content.
- No re-tuning of `SCRAPE_RATE_KB_PER_S` (kept at 8; only the unit feeding it
  changes from bytes to KiB).
- No changes to `SKILL.md` or `AGENT_MEMORY.md`.

## Decisions

### D1: Scrape the crate directory directly (`file://<root>/target/doc/<crate>`)

`docs-mcp-server` scrapes a URL root and indexes the pages under it. Pointing
it at the crate directory indexes exactly that crate's pages (verified: 348
pages for tokio). The store name stays `cargo_crates__<crate>`; the crate name
is the directory name (rustdoc uses underscores, e.g. `serde_json`).

Alternative rejected: copying or renaming pages. No benefit; the directory is
already the natural unit.

### D2: Crate = level-1 directory containing `index.html`

Verified against a real tree: all 72 real crates have `index.html`; all five
housekeeping directories lack it. This is a one-line glob plus a test, needs
no allowlist, and automatically ignores legacy `.json` files (they are files,
not directories).

Alternative rejected: a hardcoded exclusion list of housekeeping names —
fragile if rustdoc adds or renames housekeeping directories.

Alternative considered and rejected: also indexing `src/` (static HTML source
pages). Genuinely useful but out of scope per user decision; it would change
the per-crate scrape shape (source lives in `src/<crate>/`, outside
`<crate>/`) and would roughly double the scrape work.

### D3: Version from `<span class="version">` in `index.html`

Self-contained: works with `--skip-build` (no JSON, no `cargo metadata`),
exact format verified (`<span class="version">1.48.0</span>`). Extraction is a
`grep -o` on the single `index.html` file. Failure mode (no span) is
defined in the spec: error + skip + continue.

Alternative rejected: `cargo metadata` for versions — requires a build
environment, fails with `--skip-build`, and is far heavier than one grep.

### D4: `--exclude-pattern '/^$/'` on every scrape

The default pattern `**/target/**` matches every page because the whole tree
lives under `target/`. A 0-page scrape was reproduced during exploration.
`/^$/` matches nothing, and since user flags after `--` are appended **after**
the script's own `--exclude-pattern`, a user who wants a real pattern can
still pass one (last flag wins in the tool's parsing — if the tool instead
merges patterns, the script's no-op pattern is harmless either way).

### D5: `du -sk` for sizes; `stat` removed

A directory has no single-file size; `du -sk` reports KiB of disk usage,
which is the right magnitude for the scrape estimate. `du` is coreutils
(preinstalled, same class as the old `stat`), so the requirements header
swaps `stat` for `du`. The estimate formula changes mechanically from
`size_bytes / (1024 * RATE)` to `size_KiB / RATE`; the constant `8` is
unchanged.

### D6: No environment detection; plain `cargo doc` from the root

Stable `cargo doc` needs no nightly, no nix devshell, and no rustup
provisioning. The script `cd`s to the resolved root before building (the old
script did this only in the nix branch; doing it unconditionally keeps
relative paths and workspace resolution correct from any subdirectory).
`--document-private-items` is a stable flag and stays.

### D7: Playwright / HTTP path explored and rejected

`trait.impl`/`type.impl` contain JS data files (cross-crate implementors
lists) that only render under a JS engine. Verified: Playwright cannot load
`file://` URLs at all (`route.fetch: Protocol "file:" not supported`), and the
HTTP-served + Playwright path works but (a) produces duplicate `?search=`
pages in the index, (b) needs an ephemeral local server and
`DOCS_MCP_SCRAPER_SECURITY_NETWORK_ALLOW_PRIVATE_NETWORKS=true`, and (c)
the implementors data is near-empty on local pages in practice (every local
trait page's list is empty; the big lists belong to `core`/`std` traits whose
pages are not part of a local scrape). Rejected: sparse data, real
complications. The verified recipe (local HTTP server + Playwright +
`ALLOW_PRIVATE_NETWORKS`) remains on the table if a future workspace shows
rich local implementors lists.

### D8: Verbosity 0 reports only newly-scraped crates

At verbosity 0 the per-crate `[<n>/<total>] Scraped …` line is printed only for crates whose
scrape is a fresh success; a crate whose scrape reports "already exists" (already indexed)
produces no output at all. The count prefix is buffered and printed only once the scrape result
is known, so a suppressed crate leaves no dangling prefix. At verbosity 1 and above every crate
is reported as before. The scrape itself still runs for every crate (already-indexed crates are
not skipped before the scrape), so a caller-supplied `--replace` still rebuilds them and is
reported as a fresh scrape.

## Risks / Trade-offs

- [Estimate becomes less accurate: `du -sk` measures disk usage (KiB,
  block-rounded) rather than exact byte size] → acceptable; the estimate is
  inherently rough (the rate constant itself is a measured average) and the
  constant is deferred for re-tuning anyway.
- [`du -sk` is slightly slower than `stat` per crate] → negligible: 72
  invocations of a preinstalled binary against a local tree.
- [A crate directory could exist without a version span (e.g. a hand-crafted
  or partial tree)] → defined behavior: error + skip + continue; the run
  still completes.
- [Legacy `.json` files remain in `target/doc/` after migration and are
  ignored] → harmless; they are not directories and are not matched.
- [The scrape now indexes more pages per crate (HTML tree vs one JSON doc)] →
  expected; the per-crate page count is what the store is designed for, and
  the estimate uses measured directory size, so the summary line stays
  meaningful.
- [Rollback] → the script is a single file; reverting the commit restores the
  JSON flow. No store migration is involved.

## Open Questions

None — all scope questions (breaking changes, `src/`, implementors, rate
constant, AGENT_MEMORY) were resolved with the user during exploration.
