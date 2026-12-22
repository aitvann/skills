#!/usr/bin/env bash
# list-libraries.sh — print the project's libraries as a markdown document, for an
# agent choosing which library's documentation to query.
#
# Requirements (external commands):
#   Preinstalled (present on most Linux/macOS by default):
#     - cat           (printing the usage message)
#   Not preinstalled (must be installed separately):
#     - dasel          TOML parsing (>= 3.12.0, for the `plain` output format and
#                      the reduce/trim/filter query the document is built with)

set -euo pipefail

# The document's static text, named here rather than repeated at its point of
# use. The names are lowercase: shell-scripting reserves uppercase for variables
# arriving from the environment, and none of the strings does.
#
# usage_guidance carries the guidance on querying docs_mcp_server, which used to
# live in the project-libraries skill. Printing it here keeps the guidance and
# the inventory it describes in one place, so the two cannot drift apart; the
# skill is then free to point at the document instead of restating it.
#
# The string is single-quoted and carries no apostrophe, so that the backticks
# stay literal and no escaping is needed.
markdown_title="# Resources Relevant To This Project"
# shellcheck disable=SC2016 # the backticks are markdown code spans in the printed
#                            document, not shell command substitution
usage_guidance='Libraries are indexed inside `docs_mcp_server` under their `name` — the section
`## react` is indexed as `react` — and that name must be used when querying
`docs_mcp_server` for the documentation of that library. The text under a heading is
a non-exhaustive list of topics found in that library. Documentation for a needed
library that is still missing from `docs_mcp_server` must be reported to the user
immediately.'
no_libraries_message="No libraries available"

# Print usage and a detailed description of what the script does
usage() {
    cat <<'EOF'
list-libraries.sh — print the project's libraries as a markdown document.

Usage:
  list-libraries.sh [libraries.toml] [-h]

Arguments:
  libraries.toml
      Path to the TOML file listing the libraries (default:
      docs-mcp-server-libraries.toml in the current directory).
  -h, --help
      Show this help and exit.

The document opens with a title, then the guidance on using it, and then one
`## <name>` section per library that declares a name, its description
underneath. A library's `url` and `scrape-args` are left out: they are what
update-libraries.sh scrapes with, and they tell a reader choosing a library
nothing. An inventory holding no library prints a line saying so rather than a
bare title.

The guidance is printed by the script rather than kept in the project-libraries
skill, so that the guidance and the inventory it describes are produced together
and cannot drift apart.
EOF
}

# Parse args: the help flags are handled before any other argument, then the
# optional TOML path
toml_file="docs-mcp-server-libraries.toml"
while [[ $# -gt 0 ]]; do
    case "$1" in
    -h | --help)
        usage
        exit 0
        ;;
    -*)
        echo "Error: unknown flag: $1 (see --help)" >&2
        exit 1
        ;;
    *)
        toml_file="$1"
        shift
        ;;
    esac
done

[[ -f "$toml_file" ]] || {
    echo "Error: no such file: $toml_file" >&2
    exit 1
}

# The whole document is assembled inside one dasel query, so the value reaching
# the `plain` writer is a single scalar: the newlines inside a multiline
# description are then ordinary characters, and no escaping round-trip is needed.
# Each piece earns its place:
#
#   filter(has("name"))    a name is the only key a reader can act on
#   "## " + name           the heading; + concatenates strings
#   description ?? ""      a missing description is a hard error in dasel, not a null
#   .trim()                drops the newline a multiline string keeps before its
#                          closing delimiter
#   .filter($this != "")   drops that empty body, leaving a bare heading
#   reduce                 folds the sections into one string; `plain` rejects arrays
#
# The query stays single-quoted so that the shell leaves dasel's $root, $this and
# $acc alone.
# shellcheck disable=SC2016 # $root, $this and $acc are dasel variables, not shell ones
listing_query='join("\n\n", ($root.libraries ?? [])
  .filter(has("name"))
  .reduce(join("\n\n", ["## " + name, (description ?? "").trim()]
                       .filter($this != "")),
          "", $acc == "" ? $this : $acc + "\n\n" + $this)'

if ! document=$(dasel -i toml -o plain "$listing_query" <"$toml_file"); then
    echo "Error: could not read the libraries from $toml_file" >&2
    exit 1
fi

printf '%s\n\n' "$markdown_title"
printf '%s\n\n' "$usage_guidance"
if [[ -n "$document" ]]; then
    printf '%s\n' "$document"
else
    printf '%s\n' "$no_libraries_message"
fi