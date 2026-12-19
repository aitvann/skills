#!/usr/bin/env bash
# test_total_size.sh — work-estimation coverage for
# docs-mcp-server-crates/update-crate-docs.sh.
#
# Requirements (external commands):
#   Preinstalled (present on most Linux/macOS by default):
#     - grep          (picking the summary line out of the script's output)
#   Not preinstalled (must be installed separately):
#     - jq            (building the indexed-libraries fixture)
#
# Covers the summary line the script prints before the scrape loop:
#
#   - its exact "Crates total: <n>, total size: <size>, estimated time:
#     ~<duration>" form, computed from the fixture sizes;
#   - std counted in the total size and in the estimated time but not in the
#     crate count, that count being the denominator of the [<n>/<total>]
#     prefixes and std carrying no prefix;
#   - an already-indexed crate contributing about a second for the status check
#     instead of its size divided by the scrape rate;
#   - the SCRAPE_RATE_KB_PER_S override, and the validation error for a value
#     that is not a positive integer.
#
# The expected values are the ones the script's own arithmetic produces for the
# fixture sizes: integer division of the KiB sizes by the rate, summed, and the
# KiB total converted to bytes before being formatted.

set -euo pipefail

# shellcheck source-path=SCRIPTDIR
# shellcheck source=common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

# Print the summary line of a run's stdout.
summary_line() {
    grep '^Crates total: ' <<<"$script_stdout" | head -n1 || true
}

# --- the exact summary line -----------------------------------------------

setup_workspace
add_crate tokio 1.40.0 2048
add_crate serde 1.0.1 1024
add_crate hyper 0.14.0 512
run_script --skip-build
assert_exit 0 "the estimation run succeeds"
assert_log_contains "$mock_log_dir/docs-mcp-server.log" '^list ' \
    "the indexed list is served by the mock, not by a real docs-mcp-server"
assert_eq "$(summary_line)" \
    "Crates total: 3, total size: 3.5 MB, estimated time: ~2m 58s" \
    "the summary line is computed from the fixture sizes (2048+1024+512 KiB at 20 KB/s)"

# --- std is in the size and the time, but not in the count ----------------

setup_workspace
add_crate tokio 1.40.0 2048
add_crate serde 1.0.1 1024
add_std_fixture 1.83.0 8192
run_script --skip-build
assert_exit 0 "the run with std succeeds"
assert_eq "$(summary_line)" \
    "Crates total: 2, total size: 11.0 MB, estimated time: ~9m 22s" \
    "std is counted in the total size and the estimated time but not in the crate count"

# --- an already-indexed crate costs about a second ------------------------

setup_workspace
add_crate tokio 1.40.0 2048
add_crate serde 1.0.1 1024
set_indexed tokio 1.40.0 indexed
run_script --skip-build
assert_exit 0 "the run with an indexed crate succeeds"
assert_eq "$(summary_line)" \
    "Crates total: 2, total size: 3.0 MB, estimated time: ~52s" \
    "an already-indexed crate contributes ~1s instead of its size divided by the rate"

# The same fixtures without the indexed status, for the contrast.
setup_workspace
add_crate tokio 1.40.0 2048
add_crate serde 1.0.1 1024
run_script --skip-build
assert_eq "$(summary_line)" \
    "Crates total: 2, total size: 3.0 MB, estimated time: ~2m 33s" \
    "the same crates cost far longer when neither is indexed"

# --- the SCRAPE_RATE_KB_PER_S override ------------------------------------

setup_workspace
add_crate tokio 1.40.0 2048
add_crate serde 1.0.1 1024
export SCRAPE_RATE_KB_PER_S=100
run_script --skip-build
assert_exit 0 "the run with an overridden rate succeeds"
assert_eq "$(summary_line)" \
    "Crates total: 2, total size: 3.0 MB, estimated time: ~30s" \
    "SCRAPE_RATE_KB_PER_S overrides the rate the estimate divides by"

# --- the rate validation --------------------------------------------------

for bad_rate in 0 abc -5 2.5; do
    setup_workspace
    add_crate tokio 1.40.0 2048
    export SCRAPE_RATE_KB_PER_S="$bad_rate"
    run_script --skip-build
    assert_exit 1 "a SCRAPE_RATE_KB_PER_S of '$bad_rate' is refused"
    assert_contains "$script_stderr" \
        "Error: SCRAPE_RATE_KB_PER_S must be a positive integer (got: $bad_rate)" \
        "the refusal names the offending value '$bad_rate'"
done

finish