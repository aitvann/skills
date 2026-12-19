#!/usr/bin/env bash
# test_verbosity.sh — verbosity coverage for
# docs-mcp-server-crates/update-crate-docs.sh.
#
# Requirements (external commands):
#   Preinstalled (present on most Linux/macOS by default):
#     - cat           (reading the mock logs)
#     - grep          (counting the log lines a scenario asserts over)
#   Not preinstalled (must be installed separately):
#     - jq            (building the indexed-libraries fixture)
#
# Covers every verbosity level the script accepts — none, -v, -vv, -vvv, and the
# cumulative --verbose form — over a mix of a crate that is not indexed and one
# that is:
#
#   - level 0 prints nothing at all for an already-indexed crate, not even the
#     buffered "[<n>/<total>] " count prefix;
#   - -v reports every crate, whether newly scraped or already indexed, and
#     shows a "Scraping <crate>:<version>" line before each scrape;
#   - -vv shows the captured output of the commands run;
#   - --quiet reaches cargo and docs-mcp-server at levels 0 and 1, no verbosity
#     argument reaches them at level 2, and --verbose reaches them at level 3;
#   - a crate whose indexed status is "failed" is reported as being rescraped,
#     and its scrape invocation carries --replace.
#
# The verbosity argument is asserted from the mock logs rather than from the
# script's own output, so the assertion is about what the script actually handed
# to the tools. Assertions about a scrape are made over the log's `scrape` lines
# only: the `list` line always carries --quiet, whatever the level.

set -euo pipefail

# shellcheck source-path=SCRIPTDIR
# shellcheck source=common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

# Count the lines of a file matching a basic regular expression. grep's non-zero
# exit for a zero count is swallowed, so `set -e` does not abort the test.
count_lines() {
    local pattern="$1"
    local file="$2"
    local count
    count="$(grep -Ec -- "$pattern" "$file" || true)"
    printf '%s\n' "${count:-0}"
}

# The scrape lines of the docs-mcp-server log, without the `list` line (which
# always carries --quiet and would otherwise pollute a verbosity assertion).
scrape_log_lines() {
    grep '^scrape ' "$mock_log_dir/docs-mcp-server.log" || true
}

# A workspace holding one crate that is not indexed and one that is, so that
# every scenario runs over the same mix.
prepare_mix() {
    setup_workspace
    add_crate fresh_crate 1.0.0 2048
    add_crate indexed_crate 2.0.0 1024
    set_indexed indexed_crate 2.0.0 indexed
    set_scrape_behavior indexed_crate exists
}

# A workspace holding a single crate that is not indexed, with the build step
# left enabled so that the cargo invocation is observable.
prepare_single_crate() {
    setup_workspace
    add_crate tokio 1.40.0 2048
}

# --- level 0: silence for already-indexed crates --------------------------

prepare_mix
run_script --skip-build
assert_exit 0 "the level-0 run succeeds"
assert_contains "$script_stdout" "Scraped fresh_crate:1.0.0" \
    "level 0 reports a crate that was newly scraped"
assert_not_contains "$script_stdout" "indexed_crate" \
    "level 0 prints nothing about an already-indexed crate"
assert_not_contains "$script_stdout" "[2/2]" \
    "level 0 does not even print the count prefix of an already-indexed crate"
assert_contains "$script_stdout" "[1/2] Scraped fresh_crate:1.0.0" \
    "level 0 prints the count prefix of a newly-scraped crate"

# --- -v: every crate is reported ------------------------------------------

prepare_mix
run_script --skip-build -v
assert_exit 0 "the -v run succeeds"
assert_contains "$script_stdout" "Scraping fresh_crate:1.0.0 (2.0 MB)" \
    "-v shows a Scraping line before each scrape"
assert_contains "$script_stdout" "Scraping indexed_crate:2.0.0 (1.0 MB)" \
    "-v shows a Scraping line for an already-indexed crate too"
assert_contains "$script_stdout" "Scraped indexed_crate:2.0.0" \
    "-v reports every crate, whether newly scraped or already indexed"
assert_contains "$script_stdout" "[1/2] Scraping fresh_crate:1.0.0" \
    "the -v Scraping line carries the count"

# --- -vv: the captured command output is shown ----------------------------

prepare_mix
run_script --skip-build -vv
assert_exit 0 "the -vv run succeeds"
assert_contains "$script_stdout" "Scraped cargo_crates__fresh_crate" \
    "-vv shows the captured output of a successful scrape"
assert_contains "$script_stdout" "already exists" \
    "-vv shows the captured output of an already-indexed scrape"

# --- -vvv: --verbose reaches the tools ------------------------------------

prepare_single_crate
run_script -vvv
assert_exit 0 "the -vvv run succeeds"
assert_eq "$(count_lines '^scrape ' "$mock_log_dir/docs-mcp-server.log")" 1 \
    "the -vvv run makes exactly one scrape invocation"
assert_eq \
    "$(count_lines '^scrape .* --verbose' "$mock_log_dir/docs-mcp-server.log")" \
    "$(count_lines '^scrape ' "$mock_log_dir/docs-mcp-server.log")" \
    "every docs-mcp-server scrape invocation carries --verbose at -vvv"
assert_log_contains "$mock_log_dir/cargo.log" '^--verbose doc ' \
    "the cargo doc invocation carries --verbose at -vvv"

# --- the cumulative --verbose form ----------------------------------------

prepare_mix
run_script --skip-build --verbose --verbose
assert_exit 0 "the cumulative --verbose run succeeds"
assert_contains "$script_stdout" "Scraped cargo_crates__fresh_crate" \
    "two --verbose flags reach level 2, which shows the captured output"
assert_not_contains "$(scrape_log_lines)" "--quiet" \
    "level 2 hands no verbosity argument to docs-mcp-server"
assert_not_contains "$(scrape_log_lines)" "--verbose" \
    "level 2 hands no verbosity argument to docs-mcp-server"

# --- the verbosity argument forwarded at every level ----------------------

# Levels 0 and 1 hand --quiet to both tools.
prepare_single_crate
run_script
assert_exit 0 "the default-verbosity run succeeds"
assert_log_contains "$mock_log_dir/cargo.log" '^--quiet doc ' \
    "cargo receives --quiet at the default verbosity"
assert_log_contains "$mock_log_dir/docs-mcp-server.log" ' --quiet allowed_roots=' \
    "docs-mcp-server receives --quiet at the default verbosity"

prepare_single_crate
run_script -v
assert_exit 0 "the -v run succeeds"
assert_log_contains "$mock_log_dir/cargo.log" '^--quiet doc ' \
    "cargo receives --quiet at -v"
assert_log_contains "$mock_log_dir/docs-mcp-server.log" ' --quiet allowed_roots=' \
    "docs-mcp-server receives --quiet at -v"

# Level 2 hands neither --quiet nor --verbose to either tool.
prepare_single_crate
run_script -vv
assert_exit 0 "the -vv run succeeds"
cargo_log="$(cat "$mock_log_dir/cargo.log")"
assert_not_contains "$cargo_log" "--quiet" \
    "cargo receives no --quiet at -vv"
assert_not_contains "$cargo_log" "--verbose" \
    "cargo receives no --verbose at -vv"
scrape_lines="$(scrape_log_lines)"
assert_not_contains "$scrape_lines" "--quiet" \
    "docs-mcp-server receives no --quiet at -vv"
assert_not_contains "$scrape_lines" "--verbose" \
    "docs-mcp-server receives no --verbose at -vv"

# --- a failed indexed status is rescraped with --replace ------------------

setup_workspace
add_crate failed_crate 3.0.0 2048
set_indexed failed_crate 3.0.0 failed

run_script --skip-build -v
assert_exit 0 "the rescrape run succeeds"
assert_contains "$script_stdout" 'Rescraping failed_crate:3.0.0 (2.0 MB), the indexed status is "failed"' \
    "-v says why a failed status is rescraped"
assert_log_contains "$mock_log_dir/docs-mcp-server.log" '^scrape .* --replace ' \
    "the rescrape invocation carries --replace"

# The rescrape line is printed at level 0 as well, carrying the count prefix.
setup_workspace
add_crate failed_crate 3.0.0 2048
set_indexed failed_crate 3.0.0 failed
run_script --skip-build
assert_exit 0 "the level-0 rescrape run succeeds"
assert_contains "$script_stdout" '[1/1] Rescraping failed_crate:3.0.0 (2.0 MB), the indexed status is "failed"' \
    "the rescrape line is printed at level 0, carrying the count prefix"

finish