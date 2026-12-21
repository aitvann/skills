#!/usr/bin/env bash
# test_scrape_invocation.sh — invocation-shape coverage for
# project-libraries/update-libraries.sh: how the scrape-args sit among the
# other flags of the scrape invocation.
#
# Requirements (external commands):
#   Preinstalled (present on most Linux/macOS by default):
#     - cat           (reading the mock log)
#   Not preinstalled (must be installed separately):
#     - (none; common.sh checks dasel, a requirement of the script under test)
#
# Covers the position of the scrape-args in the scrape invocation:
#
#   - a library whose indexed status is "failed" is rescraped with --replace
#     ahead of its own scrape-args;
#   - the extra flags given after `--` are appended after the TOML-declared
#     arguments;
#   - --only selects the library to scrape, and the selection does not change
#     the arguments handed to it;
#   - an already-indexed library is skipped, so no scrape invocation is made
#     for it at all;
#   - --only does not add --replace to a failed library, since --only does not
#     assume --replace.

set -euo pipefail

# shellcheck source-path=SCRIPTDIR
# shellcheck source=common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

# --- a failed library is rescraped with --replace ahead of its args --------

setup_workspace
set_indexed react failed
toml=$(write_toml libs.toml '
[[libraries]]
name = "react"
url = "https://react.dev/reference/react"
scrape-args = ["--max-depth", "9"]
')
run_script "$toml"
assert_exit 0 "the run succeeds"
assert_contains "$script_stdout" 'Scraping react, the indexed status is "failed"' \
    "the rescrape reason is reported"
assert_log_contains "$mock_log_dir/docs-mcp-server.log" \
    '^scrape react https://react\.dev/reference/react --replace --max-depth 9 argc=6$' \
    "the rescrape carries --replace ahead of the library's own args"

# --- extra flags after `--` are appended after the TOML args ---------------

setup_workspace
toml=$(write_toml libs.toml '
[[libraries]]
name = "react"
url = "https://react.dev/reference/react"
scrape-args = ["--max-depth", "9"]
')
run_script "$toml" -- --scope domain
assert_exit 0 "the run succeeds"
assert_log_contains "$mock_log_dir/docs-mcp-server.log" \
    '^scrape react https://react\.dev/reference/react --max-depth 9 --scope domain argc=7$' \
    "the extra flags follow the TOML-declared arguments"

# --- --only does not change the arguments ----------------------------------

setup_workspace
toml=$(write_toml libs.toml '
default-scrape-args = ["--max-pages", "8192"]

[[libraries]]
name = "react"
url = "https://react.dev/reference/react"
scrape-args = ["--max-depth", "9"]

[[libraries]]
name = "vue"
url = "https://vuejs.org/"
')
run_script "$toml" --only react
assert_exit 0 "the run succeeds"
assert_log_contains "$mock_log_dir/docs-mcp-server.log" \
    '^scrape react https://react\.dev/reference/react --max-depth 9 argc=5$' \
    "the selected library is scraped with its own args"
assert_not_contains "$(cat "$mock_log_dir/docs-mcp-server.log")" "scrape vue" \
    "the unselected library is not scraped"

# --- an already-indexed library is skipped ---------------------------------

setup_workspace
set_indexed react
toml=$(write_toml libs.toml '
[[libraries]]
name = "react"
url = "https://react.dev/reference/react"
scrape-args = ["--max-depth", "9"]
')
run_script "$toml"
assert_exit 0 "the run succeeds"
assert_contains "$script_stdout" "react is already indexed, skipping" \
    "the indexed library is reported as skipped"
assert_not_contains "$(cat "$mock_log_dir/docs-mcp-server.log")" "scrape react" \
    "no scrape invocation is made for an already-indexed library"

# --- --only does not add --replace for a failed library --------------------

setup_workspace
set_indexed react failed
toml=$(write_toml libs.toml '
[[libraries]]
name = "react"
url = "https://react.dev/reference/react"
')
run_script "$toml" --only react
assert_exit 0 "the run succeeds"
assert_log_contains "$mock_log_dir/docs-mcp-server.log" \
    '^scrape react https://react\.dev/reference/react argc=3$' \
    "the failed library is scraped without --replace under --only"
assert_not_contains "$(cat "$mock_log_dir/docs-mcp-server.log")" "--replace" \
    "--only does not add --replace even when the indexed status is failed"

finish