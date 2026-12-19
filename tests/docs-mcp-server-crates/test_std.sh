#!/usr/bin/env bash
# test_std.sh — standard-library coverage for
# docs-mcp-server-crates/update-crate-docs.sh.
#
# Requirements (external commands):
#   Preinstalled (present on most Linux/macOS by default):
#     - grep          (picking the std scrape line out of the mock log)
#     - ln            (the symlink-farm fixture)
#     - mkdir         (the fixture directories)
#     - tail          (reading the last scrape line of the mock log)
#   Not preinstalled (must be installed separately):
#     - jq            (building the indexed-libraries fixture)
#
# Covers how the script locates and indexes the Rust standard library:
#
#   - RUST_DOCS_DIR: std is scraped last, after the workspace crates, with no
#     "[<n>/<total>] " count prefix, and with the allowed roots set to the std
#     directory itself rather than to the crates' target/doc/;
#   - the symlink-farm fixture: a nix toolchain exposes the docs through a farm
#     of symlinks into a store path, and the script resolves the tree before
#     scraping it, so the resolved directory is what reaches both the scrape URL
#     and the allowed-roots value;
#   - the rustc branch: with RUST_DOCS_DIR unset, the sysroot printed by
#     `rustc --print sysroot` is where the docs are looked for;
#   - the warning printed when RUST_DOCS_DIR names a directory that holds no
#     std/index.html;
#   - the skip behavior when the docs cannot be located at all: a note at -v,
#     silence at the default verbosity, and no std scrape invocation.
#
# The "docs cannot be located" case is simulated with a rustc mock that prints
# nothing (MOCK_RUSTC_SYSROOT unset) rather than by removing rustc from PATH,
# since the real tool may or may not be installed on the host.

set -euo pipefail

# shellcheck source-path=SCRIPTDIR
# shellcheck source=common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

# Print the std scrape line of the docs-mcp-server log.
std_scrape_line() {
    grep '^scrape cargo_crates__std ' "$mock_log_dir/docs-mcp-server.log" || true
}

# Print the allowed-roots value of a scrape log line.
allowed_roots_of() {
    printf '%s\n' "${1##*allowed_roots=}"
}

# Print the file:// URL of a scrape log line.
url_of() {
    local line="$1"
    line="${line#*scrape cargo_crates__std }"
    printf '%s\n' "${line%% *}"
}

# --- RUST_DOCS_DIR --------------------------------------------------------

setup_workspace
add_crate tokio 1.40.0 2048
add_std_fixture 1.83.0 8192
run_script --skip-build -v
assert_exit 0 "the RUST_DOCS_DIR run succeeds"
assert_contains "$script_stdout" $'\nScraping std:1.83.0 (8.0 MB)' \
    "the std Scraping line carries no count prefix"
assert_contains "$script_stdout" $'\nScraped std:1.83.0 (8.0 MB)' \
    "the std Scraped line carries no count prefix"

last_scrape="$(grep '^scrape ' "$mock_log_dir/docs-mcp-server.log" | tail -n1)"
assert_contains "$last_scrape" "cargo_crates__std" \
    "std is scraped last, after the workspace crates"

std_line="$(std_scrape_line)"
assert_eq "$(url_of "$std_line")" "file://$workspace/rust-docs/std" \
    "the std scrape URL is the std directory"
assert_eq "$(allowed_roots_of "$std_line")" "$workspace/rust-docs/std" \
    "the std scrape allows the std directory, not the crates' target/doc/"
assert_not_contains "$std_line" "$docs_path" \
    "the crates' target/doc/ is not the std allowed root"

# --- the symlink farm -----------------------------------------------------

setup_workspace
add_crate tokio 1.40.0 2048
add_std_symlink_farm 1.83.0 8192
run_script --skip-build -v
assert_exit 0 "the symlink-farm run succeeds"

std_line="$(std_scrape_line)"
assert_eq "$(url_of "$std_line")" "file://$workspace/rust-docs-store/std" \
    "the scrape URL carries the directory the farm symlinks resolve into"
assert_eq "$(allowed_roots_of "$std_line")" "$workspace/rust-docs-store/std" \
    "the allowed roots carry the resolved directory, not the farm"
assert_not_contains "$(cat "$mock_log_dir/docs-mcp-server.log")" "rust-docs-farm" \
    "the farm directory itself never reaches the scrape invocation"

# --- the rustc sysroot branch ---------------------------------------------

setup_workspace
add_crate tokio 1.40.0 2048
sysroot="$workspace/sysroot"
mkdir -p "$sysroot/share/doc/rust/html/std"
write_index_html "$sysroot/share/doc/rust/html/std/index.html" "1.83.0"
declare_du_size "$sysroot/share/doc/rust/html/std" 8192
export MOCK_RUSTC_SYSROOT="$sysroot"
run_script --skip-build -v
assert_exit 0 "the rustc-sysroot run succeeds"
assert_log_contains "$mock_log_dir/rustc.log" '^--print sysroot$' \
    "the sysroot is located through rustc --print sysroot"
std_line="$(std_scrape_line)"
assert_eq "$(url_of "$std_line")" "file://$sysroot/share/doc/rust/html/std" \
    "the std docs are taken from the rustc sysroot"

# --- RUST_DOCS_DIR without std/index.html ---------------------------------

setup_workspace
add_crate tokio 1.40.0 2048
mkdir -p "$workspace/empty-docs"
export RUST_DOCS_DIR="$workspace/empty-docs"
run_script --skip-build -v
assert_exit 0 "the run continues past a RUST_DOCS_DIR without std docs"
assert_contains "$script_stderr" \
    "Warning: RUST_DOCS_DIR is set to $workspace/empty-docs, but it has no std/index.html" \
    "a RUST_DOCS_DIR without std/index.html is warned about"
assert_eq "$(std_scrape_line)" "" \
    "nothing is scraped for std when RUST_DOCS_DIR holds no std/index.html"

# --- the docs cannot be located -------------------------------------------

setup_workspace
add_crate tokio 1.40.0 2048
run_script --skip-build -v
assert_exit 0 "the run continues when the std docs cannot be located"
assert_contains "$script_stderr" "std docs not found; skipping" \
    "-v notes that std is skipped"
assert_eq "$(std_scrape_line)" "" \
    "no std scrape invocation is logged when the docs cannot be located"
assert_not_contains "$script_stdout" "Scraped std:" \
    "std is not reported as scraped when it was skipped"

# At the default verbosity the skip is silent.
setup_workspace
add_crate tokio 1.40.0 2048
run_script --skip-build
assert_exit 0 "the level-0 run continues when the std docs cannot be located"
assert_not_contains "$script_output" "std docs not found" \
    "the default verbosity says nothing about the skipped std"
assert_eq "$(std_scrape_line)" "" \
    "no std scrape invocation is logged at the default verbosity either"

finish