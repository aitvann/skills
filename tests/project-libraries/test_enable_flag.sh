#!/usr/bin/env bash
# test_enable_flag.sh — enable-flag coverage for
# project-libraries/update-libraries.sh: the optional per-library `enable`
# key deciding whether the library is processed at all.
#
# Requirements (external commands):
#   Preinstalled (present on most Linux/macOS by default):
#     - cat           (reading the mock log)
#   Not preinstalled (must be installed separately):
#     - (none; common.sh checks dasel, a requirement of the script under test)
#
# Covers the `enable` key of a library table:
#
#   - a library declaring enable = false is skipped: the skip is reported and
#     no scrape invocation is made for it, while the enabled libraries of the
#     same file are still scraped;
#   - the skip takes precedence over the indexed state: a disabled library
#     whose indexed status is "failed" is reported as disabled, not rescraped;
#   - enable = true and an absent enable both index the library as before;
#   - --only overrides the flag: a disabled library named by --only is
#     scraped, even when its indexed status is "failed";
#   - --only naming another library leaves the disabled one unscraped, even
#     when that one is disabled too;
#   - a disabled library still counts towards the reported total;
#   - a non-boolean enable value aborts the run through dasel's own error,
#     before any scrape is made.
#
# The scrape assertions are made from the mock logs, so the assertion is about
# what the script actually handed to the tool. Every scrape assertion is
# anchored over the whole line, so an argument leaking in from somewhere else
# breaks the match.

set -euo pipefail

# shellcheck source-path=SCRIPTDIR
# shellcheck source=common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

# --- a disabled library is skipped, the enabled ones are not ---------------

setup_workspace
toml=$(write_toml libs.toml '
[[libraries]]
name = "react"
url = "https://react.dev/reference/react"
enable = false

[[libraries]]
name = "vue"
url = "https://vuejs.org/"
')
run_script "$toml"
assert_exit 0 "the run succeeds"
assert_contains "$script_stdout" "react is disabled (enable = false), skipping" \
    "the disabled library is reported as skipped"
assert_not_contains "$(cat "$mock_log_dir/docs-mcp-server.log")" "scrape react" \
    "no scrape invocation is made for a disabled library"
assert_log_contains "$mock_log_dir/docs-mcp-server.log" \
    '^scrape vue https://vuejs\.org/ argc=3$' \
    "the enabled library of the same file is still scraped"
assert_contains "$script_stdout" "Libraries total: 2" \
    "the disabled library still counts towards the total"

# --- the skip takes precedence over a failed indexed state -----------------

setup_workspace
set_indexed react failed
toml=$(write_toml libs.toml '
[[libraries]]
name = "react"
url = "https://react.dev/reference/react"
enable = false
')
run_script "$toml"
assert_exit 0 "the run succeeds"
assert_contains "$script_stdout" "react is disabled (enable = false), skipping" \
    "the disabled library is reported as skipped"
assert_not_contains "$script_stdout" "Scraping" \
    "the failed indexed state does not turn the skip into a rescrape"
assert_not_contains "$(cat "$mock_log_dir/docs-mcp-server.log")" "scrape react" \
    "no scrape invocation is made for the disabled library"

# --- enable = true indexes the library as before ---------------------------

setup_workspace
toml=$(write_toml libs.toml '
[[libraries]]
name = "react"
url = "https://react.dev/reference/react"
enable = true
')
run_script "$toml"
assert_exit 0 "the run succeeds"
assert_log_contains "$mock_log_dir/docs-mcp-server.log" \
    '^scrape react https://react\.dev/reference/react argc=3$' \
    "a library declaring enable = true is scraped"

# --- an absent enable indexes the library as before ------------------------

setup_workspace
toml=$(write_toml libs.toml '
[[libraries]]
name = "react"
url = "https://react.dev/reference/react"
')
run_script "$toml"
assert_exit 0 "the run succeeds"
assert_log_contains "$mock_log_dir/docs-mcp-server.log" \
    '^scrape react https://react\.dev/reference/react argc=3$' \
    "a library declaring no enable is scraped, the flag defaulting to true"

# --- --only overrides the flag ---------------------------------------------

setup_workspace
set_indexed react failed
toml=$(write_toml libs.toml '
[[libraries]]
name = "react"
url = "https://react.dev/reference/react"
enable = false

[[libraries]]
name = "vue"
url = "https://vuejs.org/"
enable = false
')
run_script "$toml" --only react
assert_exit 0 "the run succeeds"
assert_log_contains "$mock_log_dir/docs-mcp-server.log" \
    '^scrape react https://react\.dev/reference/react argc=3$' \
    "the disabled library named by --only is scraped"
assert_not_contains "$(cat "$mock_log_dir/docs-mcp-server.log")" "scrape vue" \
    "the disabled library not named by --only is not scraped"

# --- a non-boolean enable value aborts the run -----------------------------

setup_workspace
toml=$(write_toml libs.toml '
[[libraries]]
name = "react"
url = "https://react.dev/reference/react"
enable = "false"
')
run_script "$toml"
assert_exit 1 "a non-boolean enable value aborts the run through dasel's own error"
assert_not_contains "$script_output" "Scraping" \
    "no scrape is made when the file aborts the run"

finish