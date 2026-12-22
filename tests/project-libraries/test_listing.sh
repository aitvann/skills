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
#   - the guidance on querying docs_mcp_server is printed between the title and
#     the sections, and is printed for an empty inventory too;
#   - a multiline description's lines survive into the document, and the newline a
#     multiline string keeps before its closing delimiter does not pile up blank
#     lines before the following heading;
#   - an entry with no description renders as a bare heading;
#   - an entry with no name contributes no section;
#   - a library's url and scrape-args appear nowhere in the document;
#   - an inventory holding no library prints the title and the
#     "No libraries available" line, and exits successfully;
#   - unusable input fails loudly, with no partial document printed;
#   - with no argument the inventory is located by walking up from the current
#     directory, by its exact name rather than by a *.toml glob, and a search
#     that finds nothing reports the search;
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

# --- the guidance frames the document -------------------------------------

setup_workspace
toml=$(write_toml libs.toml '
[[libraries]]
name = "react"
description = "The React library"
url = "https://react.dev/reference/react"
')
run_script "$toml"
assert_exit 0 "the run succeeds"
# The guidance is the skill's former "Understanding The Output" section, moved
# here so that the guidance and the inventory it describes are printed together.
# Each sentence earns its place: the indexing name is what a query is made with,
# the description caveat stops a reader treating the list as complete, and the
# reporting rule covers the library the document does not list.
assert_contains "$script_output" \
    'Libraries are indexed inside `docs_mcp_server` under their `name`' \
    "the guidance names the library's indexing key"
assert_contains "$script_output" \
    'that name must be used when querying' \
    "the guidance ties a query to that name"
assert_contains "$script_output" \
    'non-exhaustive list of topics' \
    "the guidance marks a description as non-exhaustive"
assert_contains "$script_output" \
    'must be reported to the user' \
    "the guidance requires a missing library to be reported"
# The guidance precedes the sections, so a reader meets the rules before the list.
assert_contains "$script_output" \
    'immediately.

## react' \
    "the guidance is printed before the first section"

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

Libraries are indexed inside `docs_mcp_server` under their `name` — the section
`## react` is indexed as `react` — and that name must be used when querying
`docs_mcp_server` for the documentation of that library. The text under a heading is
a non-exhaustive list of topics found in that library. Documentation for a needed
library that is still missing from `docs_mcp_server` must be reported to the user
immediately.

## react

Hooks into the reconciler
for fine-grained control

## vue

The progressive framework' \
    "the document is the title, the guidance and one section per library"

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

Libraries are indexed inside `docs_mcp_server` under their `name` — the section
`## react` is indexed as `react` — and that name must be used when querying
`docs_mcp_server` for the documentation of that library. The text under a heading is
a non-exhaustive list of topics found in that library. Documentation for a needed
library that is still missing from `docs_mcp_server` must be reported to the user
immediately.

No libraries available' \
    "an empty inventory states that no libraries are available, guidance and all"

# --- the inventory is located by walking up --------------------------------

# With no argument the script searches upwards from the current directory, so it
# runs from anywhere inside the project rather than only from its root.
setup_workspace
write_toml docs-mcp-server-libraries.toml '
[[libraries]]
name = "react"
description = "The React library"
url = "https://react.dev/reference/react"
'
nested=$(make_subdir nested/deeper)
run_script_from "$nested"
assert_exit 0 "a run from a nested directory succeeds"
assert_contains "$script_output" "## react" \
    "the inventory is found by walking up to the directory holding it"

# A root marker does not end the search. A nested repository or a vendored
# checkout must not stop the walk from reaching the inventory above it.
setup_workspace
write_toml docs-mcp-server-libraries.toml '
[[libraries]]
name = "react"
description = "The React library"
url = "https://react.dev/reference/react"
'
project=$(make_subdir project)
touch "$project/.git"
run_script_from "$project"
assert_exit 0 "a directory holding a marker still walks up"
assert_contains "$script_output" "## react" "the marker does not end the search"

# The name is matched exactly. A Cargo.toml beside the inventory parses as TOML
# and holds no libraries section, so a glob would print an empty document as
# though the project declared none.
setup_workspace
write_toml docs-mcp-server-libraries.toml '
[[libraries]]
name = "react"
description = "The React library"
url = "https://react.dev/reference/react"
'
write_toml Cargo.toml '# a rust workspace'
run_script
assert_exit 0 "the run succeeds"
assert_contains "$script_output" "## react" \
    "the inventory is read, not the Cargo.toml beside it"

# An explicit path names one file and is used as written: searching upwards from
# it would substitute a different project's inventory for the one asked for.
setup_workspace
write_toml docs-mcp-server-libraries.toml '
[[libraries]]
name = "stray"
description = "Another project entirely"
url = "https://example.com/"
'
project=$(make_subdir project)
write_toml project/asked.toml '
[[libraries]]
name = "react"
description = "The React library"
url = "https://react.dev/reference/react"
'
run_script_from "$project" asked.toml
assert_exit 0 "the explicit path is used"
assert_contains "$script_output" "## react" "the named file is the one printed"
assert_not_contains "$script_output" "stray" \
    "the inventory found by walking up is not substituted"

# A search that finds nothing reports the search, rather than naming a file that
# was never located.
setup_workspace
run_script
assert_exit 1 "a run that finds no inventory fails"
assert_contains "$script_stderr" "no docs-mcp-server-libraries.toml found" \
    "the error names the search that came up empty"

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