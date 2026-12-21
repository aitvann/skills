#!/usr/bin/env bash
# test_listing.sh — coverage for project-libraries/list-libraries.sh: the markdown
# document it prints for an agent choosing which library to query.
#
# Requirements (external commands):
#   Preinstalled (present on most Linux/macOS by default):
#     - cat           (reading the captured output of a run)
#   Not preinstalled (must be installed separately):
#     - (none; common.sh checks dasel, a requirement of the script under test)
#
# Covers the document the script prints:
#
#   - a multiline description's lines survive into the document, and the newline a
#     multiline string keeps before its closing delimiter does not pile up blank
#     lines before the following heading;
#   - an entry with no description renders as a bare heading;
#   - an entry with no name contributes no section;
#   - a library's url and scrape-args appear nowhere in the document;
#   - an inventory holding no library prints the title and the
#     "No libraries available" line, and exits successfully;
#   - unusable input fails loudly, with no partial document printed;
#   - --help prints a usage message and exits successfully.
#
# The script under test reaches no external command beyond dasel, which the suite
# runs for real, so it needs no mock of its own: the docs-mcp-server mock and its
# fixtures stay irrelevant to every scenario here.

set -euo pipefail

# shellcheck source-path=SCRIPTDIR
# shellcheck source=common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

use_script list-libraries

# --- a multiline description survives, with no extra blank line ------------

setup_workspace
toml=$(write_toml libs.toml '
[[libraries]]
name = "react"
description = """
Hooks into the reconciler
for fine-grained control
"""
url = "https://react.dev/reference/react"

[[libraries]]
name = "vue"
description = "The progressive framework"
url = "https://vuejs.org/"
')
run_script "$toml"
assert_exit 0 "the run succeeds"
# The whole document is compared, so the title, the section separator and the
# trimmed trailing newline of the multiline string are pinned together: dropping
# the trim puts three newlines before "## vue" instead of one blank line.
assert_eq "$script_output" \
    '# Resources Relevant To This Project

## react

Hooks into the reconciler
for fine-grained control

## vue

The progressive framework' \
    "the document is the title followed by one section per library"

# --- an entry with no description is a bare heading ------------------------

setup_workspace
toml=$(write_toml libs.toml '
[[libraries]]
name = "jq"
url = "https://jqlang.org/manual/"

[[libraries]]
name = "react"
description = "Command-line JSON processor"
url = "https://jqlang.org/"
')
run_script "$toml"
assert_exit 0 "the run succeeds"
assert_contains "$script_output" "## jq

## react" \
    "an entry with no description is a bare heading, the next heading following it without intervening blank lines"

# --- an entry with no name contributes no section --------------------------

setup_workspace
toml=$(write_toml libs.toml '
[[libraries]]
description = "An entry with no name"
url = "https://example.com/"

[[libraries]]
name = "vue"
description = "The progressive framework"
url = "https://vuejs.org/"
')
run_script "$toml"
assert_exit 0 "the run succeeds"
assert_contains "$script_output" "## vue" "the named entry is listed"
assert_not_contains "$script_output" "An entry with no name" \
    "the nameless entry contributes no section"

# --- a library's url and scrape-args stay out of the document --------------

setup_workspace
toml=$(write_toml libs.toml '
[[libraries]]
name = "react"
description = "The React library"
url = "https://react.dev/reference/react"
scrape-args = ["--max-depth", "9"]
')
run_script "$toml"
assert_exit 0 "the run succeeds"
assert_contains "$script_output" "## react" "the library is listed"
assert_not_contains "$script_output" "https://react.dev/reference/react" \
    "the url is not in the document"
assert_not_contains "$script_output" "--max-depth" \
    "the scrape-args are not in the document"

# --- an empty inventory says so --------------------------------------------

setup_workspace
toml=$(write_toml libs.toml '# no libraries declared')
run_script "$toml"
assert_exit 0 "the run succeeds"
assert_eq "$script_output" \
    '# Resources Relevant To This Project

No libraries available' \
    "an empty inventory states that no libraries are available"

# --- unusable input fails loudly -------------------------------------------

setup_workspace
run_script no-such-file.toml
assert_exit 1 "a missing input file fails the run"
assert_contains "$script_stderr" "no-such-file.toml" \
    "the error names the path that could not be read"
assert_not_contains "$script_stdout" "Resources Relevant" \
    "no document is printed for input that could not be read"

toml=$(write_toml bad.toml 'this is not = = toml')
run_script "$toml"
assert_exit 1 "unparseable TOML fails the run"
assert_not_contains "$script_stdout" "Resources Relevant" \
    "no document is printed for input that could not be parsed"

# --- the help command ------------------------------------------------------

setup_workspace
run_script --help
assert_exit 0 "the help command succeeds"
assert_contains "$script_output" "Usage" "the help prints a usage message"

finish