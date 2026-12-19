#!/usr/bin/env bash
# test_guards.sh — guard coverage for
# docs-mcp-server-crates/update-crate-docs.sh.
#
# Requirements (external commands):
#   Preinstalled (present on most Linux/macOS by default):
#     - cat           (reading a mock log that may or may not exist)
#   Not preinstalled (must be installed separately):
#     - jq            (a requirement of the script under test)
#
# Covers the two guards the script applies before doing any work:
#
#   - refusal to run when CARGO_TARGET_DIR is set, since both the build step and
#     the scrape step rely on the fixed <root>/target/doc/ path. The error names
#     the value that is currently set, and the run exits non-zero before the
#     build step, so cargo is never invoked;
#   - rejection of an unknown flag given before the `--` delimiter. The
#     delimiter is the boundary: a flag handed after it is not the script's to
#     interpret but the docs-mcp-server's, so it is forwarded rather than
#     rejected.

set -euo pipefail

# shellcheck source-path=SCRIPTDIR
# shellcheck source=common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

# Print the contents of a mock log, or nothing when the mock was never reached.
mock_log() {
    local file="$1"
    if [[ -f "$file" ]]; then
        cat "$file"
    fi
}

# --- CARGO_TARGET_DIR -----------------------------------------------------

setup_workspace
add_crate tokio 1.40.0 2048
export CARGO_TARGET_DIR="$workspace/custom-target"
run_script --skip-build
assert_exit 1 "a set CARGO_TARGET_DIR is refused"
assert_contains "$script_stderr" \
    "Error: CARGO_TARGET_DIR is not supported (currently: $workspace/custom-target)" \
    "the refusal names the value CARGO_TARGET_DIR currently holds"
assert_eq "$(mock_log "$mock_log_dir/cargo.log")" "" \
    "the guard fires before the build step, so cargo is never invoked"
assert_eq "$(mock_log "$mock_log_dir/docs-mcp-server.log")" "" \
    "the guard fires before anything is scraped"

# --- an unknown flag before the delimiter ---------------------------------

setup_workspace
add_crate tokio 1.40.0 2048
run_script --skip-build --bogus
assert_exit 1 "an unknown flag before the -- delimiter is rejected"
assert_contains "$script_stderr" "Error: unknown flag: --bogus (see --help)" \
    "the rejection names the offending flag"
assert_eq "$(mock_log "$mock_log_dir/docs-mcp-server.log")" "" \
    "the run stops before scraping when a flag is rejected"

# --- the delimiter is the boundary ----------------------------------------

# A flag after `--` belongs to docs-mcp-server, so it is forwarded, not rejected.
setup_workspace
add_crate tokio 1.40.0 2048
run_script --skip-build -- --dry-run
assert_exit 0 "a flag after the -- delimiter is not rejected"
assert_log_contains "$mock_log_dir/docs-mcp-server.log" ' --dry-run allowed_roots=' \
    "a flag after the -- delimiter reaches the scrape invocation"

finish