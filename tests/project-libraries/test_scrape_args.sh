#!/usr/bin/env bash
# test_scrape_args.sh — scrape-args coverage for
# project-libraries/update-libraries.sh.
#
# Requirements (external commands):
#   Preinstalled (present on most Linux/macOS by default):
#     - grep          (picking a library's scrape line out of the mock log)
#   Not preinstalled (must be installed separately):
#     - (none; common.sh checks dasel, a requirement of the script under test)
#
# Covers the two optional TOML keys that pass arguments to
# `docs-mcp-server scrape`:
#
#   - a library's scrape-args are handed to its scrape invocation, one array
#     element per argument;
#   - the file-wide default-scrape-args apply to a library declaring none;
#   - a library's own scrape-args override the file-wide defaults, and a
#     declared-empty scrape-args overrides them with no arguments at all;
#   - a file declaring neither key scrapes with no extra arguments, leaving
#     docs-mcp-server's own defaults in play;
#   - an argument containing spaces keeps its boundary: the mock's argc token
#     counts it as the one argument it is.
#
# The arguments are asserted from the mock logs rather than from the script's
# own output, so the assertion is about what the script actually handed to the
# tool. Every scrape assertion is anchored over the whole line, so an argument
# leaking in from somewhere else breaks the match.

set -euo pipefail

# shellcheck source-path=SCRIPTDIR
# shellcheck source=common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

# --- a library's own scrape-args reach its scrape --------------------------

setup_workspace
toml=$(write_toml libs.toml '
[[libraries]]
name = "react"
url = "https://react.dev/reference/react"
scrape-args = ["--max-depth", "9"]
')
run_script "$toml"
assert_exit 0 "the run succeeds"
assert_log_contains "$mock_log_dir/docs-mcp-server.log" \
    '^scrape react https://react\.dev/reference/react --max-depth 9 argc=5$' \
    "react is scraped with its own scrape-args, one element per argument"

# --- the file-wide defaults apply to a library declaring none --------------

setup_workspace
toml=$(write_toml libs.toml '
default-scrape-args = ["--max-pages", "8192"]

[[libraries]]
name = "jq"
url = "https://jqlang.org/manual/"
')
run_script "$toml"
assert_exit 0 "the run succeeds"
assert_log_contains "$mock_log_dir/docs-mcp-server.log" \
    '^scrape jq https://jqlang\.org/manual/ --max-pages 8192 argc=5$' \
    "the default-scrape-args apply to a library declaring none"

# --- a library's own scrape-args override the defaults ---------------------

setup_workspace
toml=$(write_toml libs.toml '
default-scrape-args = ["--max-pages", "8192"]

[[libraries]]
name = "react"
url = "https://react.dev/reference/react"
scrape-args = ["--max-depth", "9"]

[[libraries]]
name = "jq"
url = "https://jqlang.org/manual/"
')
run_script "$toml"
assert_exit 0 "the run succeeds"
assert_log_contains "$mock_log_dir/docs-mcp-server.log" \
    '^scrape react https://react\.dev/reference/react --max-depth 9 argc=5$' \
    "react is scraped with its own scrape-args"
react_line=$(grep '^scrape react ' "$mock_log_dir/docs-mcp-server.log" || true)
assert_not_contains "$react_line" '--max-pages' \
    "the file-wide defaults do not leak into a library declaring its own args"
assert_log_contains "$mock_log_dir/docs-mcp-server.log" \
    '^scrape jq https://jqlang\.org/manual/ --max-pages 8192 argc=5$' \
    "jq, declaring none, still receives the file-wide defaults"

# --- a declared-empty scrape-args overrides the defaults with none ---------

setup_workspace
toml=$(write_toml libs.toml '
default-scrape-args = ["--max-pages", "8192"]

[[libraries]]
name = "jq"
url = "https://jqlang.org/manual/"
scrape-args = []
')
run_script "$toml"
assert_exit 0 "the run succeeds"
assert_log_contains "$mock_log_dir/docs-mcp-server.log" \
    '^scrape jq https://jqlang\.org/manual/ argc=3$' \
    "a declared-empty scrape-args overrides the defaults with no arguments"

# --- a file declaring neither key scrapes plainly --------------------------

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
    "the scrape carries no extra arguments when neither key is declared"

# --- an argument containing spaces keeps its boundary ----------------------

setup_workspace
toml=$(write_toml libs.toml '
[[libraries]]
name = "lib"
url = "https://lib.example/"
scrape-args = ["--header", "X-Test: hello world"]
')
run_script "$toml"
assert_exit 0 "the run succeeds"
assert_log_contains "$mock_log_dir/docs-mcp-server.log" \
    '^scrape lib https://lib\.example/ --header X-Test: hello world argc=5$' \
    "an argument containing spaces is handed over as the one argument it is"

finish