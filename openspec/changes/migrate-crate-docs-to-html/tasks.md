# Tasks

The file under change is `docs-mcp-server-crates/update-crate-docs.sh` (single
bash file). Everything below refers to it. The current (pre-change) file is
the reference for all "replace" descriptions.

## 1. Script rewrite

- [x] 1.1 Replace the top-of-file comment. Line 1 becomes
  `# update-crate-docs.sh — generate HTML docs for every crate in the
  workspace and index them into the docs-mcp-server document store.` The
  requirements block becomes exactly:
  ```
  # Requirements (external commands):
  #   Preinstalled (present on most Linux/macOS by default):
  #     - du            (disk usage in KiB, for the size estimate)
  #   Not preinstalled (must be installed separately):
  #     - jq            JSON parsing
  #     - cargo         (build step)
  #     - docs-mcp-server  the tool that indexes the docs
  ```
  Verify: `rg -n 'stat|nix|rustup' docs-mcp-server-crates/update-crate-docs.sh`
  returns no hits, and `rg -n 'du ' docs-mcp-server-crates/update-crate-docs.sh`
  shows the header line.
- [x] 1.2 Rewrite the `usage()` heredoc. Keep the `Usage:` line, the
  `--skip-build`, `--`, `-v/--verbose`, and `-h/--help` argument entries
  (adjusting `--skip-build` to say it indexes whatever HTML crate directories
  already exist in `<root>/target/doc/`), and the `docs-mcp-server flags
  (after --)` section (its example scrape line becomes
  `docs-mcp-server scrape cargo_crates__<crate> file://<root>/target/doc/<crate> --version <ver> ...`).
  Rewrite the `What the script does:` numbered list to: (1) root resolution
  — unchanged text (flake.nix, shell.nix, Cargo.toml or .git); (2) refuse to
  run if `CARGO_TARGET_DIR` is set — unchanged text; (3) generate HTML docs
  (unless `--skip-build`) with the default stable toolchain via
  `cargo doc --workspace --all-features --document-private-items`, writing a
  directory per crate (workspace members and all dependencies) to
  `<root>/target/doc/<crate>/`; (4) create `<root>/target/doc/` if missing —
  unchanged text; (5) for every crate directory under `<root>/target/doc/`
  containing an `index.html` (level 1, no recursion): derive the crate name
  from the directory name, read the version from the
  `<span class="version">…</span>` element in its `index.html`, and index it
  with
  `DOCS_MCP_SCRAPER_SECURITY_FILE_ACCESS_ALLOWED_ROOTS=<root>/target/doc docs-mcp-server scrape cargo_crates__<crate> file://<root>/target/doc/<crate> --version <ver> --exclude-pattern '/^$/' <flags after ->`
  — keep the "already exists is treated as success" sentence. No mention of
  nightly, `-Z`, `--output-format json`, nix, or rustup anywhere in the
  heredoc. Verify: `bash docs-mcp-server-crates/update-crate-docs.sh --help`
  prints the new text; `rg -n 'nightly|output-format|rustup|nix' docs-mcp-server-crates/update-crate-docs.sh`
  returns no hits.
- [x] 1.3 Remove the environment-detection machinery and replace the build
  section. Delete `cargo_doc_args=(...)`, the `detect_env()` function,
  `env="$(detect_env)"`, and the `if [[ "$verbose" -ge 1 ]]; then echo
  "Environment: ${env}"; fi` block. The build block (currently the
  `if [[ "$skip_build" -eq 0 ]]; then case "$env" in ... esac fi` section)
  becomes:
  ```bash
  # Generate HTML docs with the default stable toolchain
  if [[ "$skip_build" -eq 0 ]]; then
      cd "$root"
      cargo "${verbosity_args[@]}" doc --workspace --all-features --document-private-items
  fi
  ```
  Keep the `CARGO_TARGET_DIR` guard, `docs_path="${root}/target/doc"`, and
  `mkdir -p "${docs_path}"` exactly where they are. Verify:
  `bash -n docs-mcp-server-crates/update-crate-docs.sh` passes and
  `rg -n 'detect_env|-Z |unstable-options|nix develop|rustup' docs-mcp-server-crates/update-crate-docs.sh`
  returns no hits.
- [x] 1.4 Replace discovery, version, and size in the estimate loop. Change
  the glob from `doc_files=("${docs_path}/"*.json)` to
  `doc_dirs=("${docs_path}/"*/)` (keep the `shopt -s nullglob` /
  `shopt -u nullglob` pair). In the estimate loop, iterate `for d in
  "${doc_dirs[@]}"` with the guard `[[ -d "$d" && -f "$d/index.html" ]] ||
  continue`; derive the crate name with `cn="$(basename "$d")"`; get the
  version with
  `cv="$(grep -o '<span class="version">[^<]*</span>' "${d}index.html" | head -n1 | sed -e 's/<span class="version">//' -e 's/<\/span>//')"`;
  and the size in KiB with `size=$(du -sk "$d" | awk '{print $1}')`. The
  already-indexed branch keeps `total_estimate_seconds=$((total_estimate_seconds + 1))`;
  the other branch becomes
  `total_estimate_seconds=$((total_estimate_seconds + size / SCRAPE_RATE_KB_PER_S))`
  (the old expression divided bytes by `1024 * SCRAPE_RATE_KB_PER_S`; the
  constant itself is unchanged). `total_size` now accumulates KiB, so the
  summary line passes bytes to the unchanged byte-based `format_size`:
  `format_size $((total_size * 1024))`. Verify: `bash -n` passes;
  `rg -n 'stat -c|crate_version|doc_files' docs-mcp-server-crates/update-crate-docs.sh`
  returns no hits.
- [x] 1.5 Replace the per-crate scrape invocation in the second loop. Same
  loop header change as 1.4 (`doc_dirs`, directory + `index.html` guard);
  `crate_name="$(basename "$d")"`, `crate_version` from the same
  `grep`/`sed` on `"${d}index.html"` (if the result is empty, print
  `Error: no version found in ${d}index.html` to stderr, print a newline if
  the `[n/total] ` prefix is dangling, and `continue`), `file_size` in KiB
  from `du -sk "$d" | awk '{print $1}'`. The scrape command becomes:
  ```bash
  scrape_output=$(DOCS_MCP_SCRAPER_SECURITY_FILE_ACCESS_ALLOWED_ROOTS="$docs_path" \
      docs-mcp-server \
      scrape \
      "cargo_crates__${crate_name}" \
      "file://${d}" \
      --version \
      "${crate_version}" \
      --exclude-pattern '/^$/' \
      "${verbosity_args[@]}" \
      "${docs_mcp_flags[@]}" 2>&1) || scrape_rc=$?
  ```
  (`--exclude-pattern '/^$/'` comes before the user flags so a flag after
  `--` can still override it.) The `Scraping`/`Scraped` lines keep their
  format but pass `format_size $((file_size * 1024))`. All other loop logic
  (count prefix, already-exists handling, error handling, `-vv` output
  passthrough) is unchanged. Verify: `bash -n` passes;
  `rg -n "exclude-pattern" docs-mcp-server-crates/update-crate-docs.sh`
  shows the new argument in the scrape invocation.

## 2. Verification against a real project

- [x] 2.1 Syntax check: `bash -n docs-mcp-server-crates/update-crate-docs.sh`
  exits 0.
- [x] 2.2 Guard test: from `~/code/current-location`, run
  `CARGO_TARGET_DIR=/tmp/should-fail .agents/skills/docs-mcp-server-crates/update-crate-docs.sh`
  (the installed copy, before swapping in the new one) — this only checks
  the guard logic is reachable; after the swap, run the same command with
  the new script and verify it prints the `CARGO_TARGET_DIR is not
  supported` error and exits non-zero without building or scraping.
- [x] 2.3 Timed run per the AGENT_MEMORY procedure (copy the repo script over
  the installed skill copy in `~/code/current-location`, run
  `timeout 10 "$SKILL_DIR/update-crate-docs.sh"`, restore the original).
  Verify the output starts with a
  `Crates total: 72, total size: <…>, estimated time: ~<…>` line (72 is the
  current crate count in that workspace; a different count is acceptable if
  the workspace changed, but 0 is not) followed by `[1/72] Scraped
  <crate>:<version> (<size>)` lines; exit status 124 (timeout) is expected
  and not an error.
- [x] 2.4 Store integrity: after the timed run,
  `docs-mcp-server list --output json --quiet --no-logo | jq -r '.[] | select(.name | startswith("cargo_crates__")) | .name' | sort -u | wc -l`
  reports the same number of `cargo_crates__` entries as before the run, and
  `docs-mcp-server list --output json --quiet --no-logo | jq -r '.[] | select(.name == "cargo_crates__tokio") | .versions[].version'`
  still reports tokio's version.
- [x] 2.5 Help output: `bash docs-mcp-server-crates/update-crate-docs.sh
  --help` shows the rewritten usage (HTML directories, version from
  `index.html`, no nightly/JSON/nix/rustup references) and exits 0.
