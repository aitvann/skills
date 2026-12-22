#!/usr/bin/env bash
# test_hide_flag.sh — hide-flag coverage for project-libraries/list-libraries.sh:
# the optional per-library `hide` key deciding whether the library appears in the
# markdown document.
#
# Requirements (external commands):
#   Preinstalled (present on most Linux/macOS by default):
#     - cat           (reading the captured output of a run)
#   Not preinstalled (must be installed separately):
#     - (none; common.sh checks dasel, a requirement of the script under test)
#
# Covers the `hide` key of a library table:
#
#   - a library declaring hide = true is left out of the document — neither its
#     heading nor its description — while the libraries of the same file that
#     declare none are still listed;
#   - hide = false and an absent hide both list the library as usual;
#   - an inventory whose every library is hidden prints the title, the guidance
#     and the "No libraries available" line;
#   - the listing reads no `enable`: a library update-libraries.sh would skip
#     is still listed, the two flags being independent;
#   - a non-boolean hide value aborts the run through dasel's own error, with
#     no partial document printed.
#
# The script under test reaches no external command beyond dasel, which the suite
# runs for real, so it needs no mock of its own: the docs-mcp-server mock and its
# fixtures stay irrelevant to every scenario here.
#
# The guidance printed with the document names "react" as its example section
# ("the section `## react` is indexed as `react`"), so a hidden library is
# never named react in these tests: "## react" would be found in the guidance
# even when the section is gone. Presence is asserted through a library's
# description, which the guidance does not carry.

set -euo pipefail

# shellcheck source-path=SCRIPTDIR
# shellcheck source=common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

use_script list-libraries

# --- a hidden library is left out, the others are listed -------------------

setup_workspace
toml=$(write_toml libs.toml '
[[libraries]]
name = "vue"
description = "The Vue library"
url = "https://vuejs.org/"
hide = true

[[libraries]]
name = "react"
description = "The React library"
url = "https://react.dev/reference/react"
')
run_script "$toml"
assert_exit 0 "the run succeeds"
assert_not_contains "$script_output" "## vue" \
    "the hidden library has no section"
assert_not_contains "$script_output" "The Vue library" \
    "the hidden library's description is not in the document"
assert_contains "$script_output" "The React library" \
    "the library declaring no hide is still listed"

# --- hide = false lists the library as usual -------------------------------

setup_workspace
toml=$(write_toml libs.toml '
[[libraries]]
name = "react"
description = "The React library"
url = "https://react.dev/reference/react"
hide = false
')
run_script "$toml"
assert_exit 0 "the run succeeds"
assert_contains "$script_output" "## react" \
    "a library declaring hide = false is listed"
assert_contains "$script_output" "The React library" \
    "the library declaring hide = false carries its description"

# --- an absent hide lists the library as usual -----------------------------

setup_workspace
toml=$(write_toml libs.toml '
[[libraries]]
name = "react"
description = "The React library"
url = "https://react.dev/reference/react"
')
run_script "$toml"
assert_exit 0 "the run succeeds"
assert_contains "$script_output" "The React library" \
    "a library declaring no hide is listed, the flag defaulting to false"

# --- an inventory whose every library is hidden says so --------------------

setup_workspace
toml=$(write_toml libs.toml '
[[libraries]]
name = "vue"
description = "The Vue library"
url = "https://vuejs.org/"
hide = true
')
run_script "$toml"
assert_exit 0 "the run succeeds"
assert_contains "$script_output" "No libraries available" \
    "an inventory whose every library is hidden states that no libraries are available"
assert_not_contains "$script_output" "## vue" \
    "the hidden library has no section"
assert_not_contains "$script_output" "The Vue library" \
    "the hidden library's description is not in the document"

# --- the listing reads no enable -------------------------------------------

setup_workspace
toml=$(write_toml libs.toml '
[[libraries]]
name = "react"
description = "The React library"
url = "https://react.dev/reference/react"
enable = false
')
run_script "$toml"
assert_exit 0 "the run succeeds"
assert_contains "$script_output" "## react" \
    "the listing reads no enable: a library update-libraries.sh would skip is still listed"
assert_contains "$script_output" "The React library" \
    "the skipped library's description is in the document"

# --- a non-boolean hide value aborts the run -------------------------------

setup_workspace
toml=$(write_toml libs.toml '
[[libraries]]
name = "react"
description = "The React library"
url = "https://react.dev/reference/react"
hide = "true"
')
run_script "$toml"
assert_exit 1 "a non-boolean hide value aborts the run through dasel's own error"
assert_not_contains "$script_stdout" "Resources Relevant" \
    "no document is printed for input that could not be parsed"

finish