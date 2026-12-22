#!/usr/bin/env bash
# common.sh — shared helper library for the project-libraries test suite.
# It is sourced by every test_*.sh file and is not a test itself: the suite
# runner only executes files named test_*.sh.
#
# Requirements (external commands):
#   Preinstalled (present on most Linux/macOS by default):
#     - cat           (reading the captured output of a run)
#     - dirname       (locating the repository root from BASH_SOURCE)
#     - mktemp        (the temporary workspace and the capture files)
#     - rm            (the teardown trap)
#   Not preinstalled (must be installed separately):
#     - dasel         (the script under test parses the TOML file with it)
#
# The dasel requirement is checked when this library is sourced, so a suite
# that grows a helper library of its own checks its own dependencies and the
# repository runner stays free of suite-specific knowledge. The script under
# test is served the mock docs-mcp-server through PATH; the real dasel is used,
# since the TOML parsing under test is dasel's.
#
# The library computes its own paths from BASH_SOURCE, so a test works from any
# working directory:
#
#   skill_dir   tests/project-libraries/
#   mocks_bin   tests/project-libraries/mocks/bin/
#   repo_root   the repository root
#   script_under_test   the script under test: project-libraries/update-libraries.sh
#                       by default, repointed by use_script
#
# What it provides:
#
#   setup_workspace              a fresh temporary workspace, with the mocks bin
#                                prepended to PATH and a fresh MOCK_LOG_DIR.
#                                MOCK_DMS_LIST_FILE points at an empty
#                                indexed-list fixture and MOCK_DMS_SCRAPE_FAIL
#                                is unset, so the ambient environment cannot
#                                leak into a result. Calling it again tears the
#                                previous workspace down.
#   write_toml <name> <content>  writes a TOML fixture into the workspace and
#                                echoes its path.
#   set_indexed <name> [status]  append the library to the indexed-list
#                                fixture, with the given indexed status
#                                (default "indexed").
#   set_scrape_fail <name>       configure the docs-mcp-server mock to fail
#                                the scrape of a library.
#   make_subdir <path>           create a directory inside the workspace and
#                                echo its path. A script that locates its input
#                                by walking up from the current directory is
#                                exercised from a directory that is not the
#                                workspace root, and the workspace path stays
#                                owned by this library.
#   use_script <name>            point the suite at another script of this skill,
#                                named without its .sh suffix. The default is
#                                update-libraries.sh, so a test naming no script
#                                exercises that one.
#   run_script <args...>         run the script under test inside the workspace,
#                                capturing stdout, stderr and the exit code into
#                                script_stdout, script_stderr, script_output and
#                                script_exit. It always returns zero, so a
#                                failing run under test does not abort the test.
#   run_script_from <dir> <args...>
#                                the same run from a directory of the caller's
#                                choosing. A script that locates its input by
#                                walking up from the current directory needs a
#                                directory other than the workspace root to be
#                                worth testing.
#
# The assertion helpers record a failure instead of aborting, so one run reports
# every broken expectation:
#
#   assert_contains <haystack> <needle> <description>
#   assert_not_contains <haystack> <needle> <description>
#   assert_eq <actual> <expected> <description>
#   assert_log_contains <log_file> <pattern> <description>
#   assert_exit <expected> <description>
#
#   finish               report the failure count and exit non-zero when any
#                        assertion failed.
#
# The assertion helpers take plain strings, so a caller reads a file's contents
# into a variable first:
#
#   log=$(cat "$mock_log_dir/docs-mcp-server.log")
#   assert_log_contains "$mock_log_dir/docs-mcp-server.log" \
#       'scrape react .* --max-depth 9' 'react is scraped with its own args'

set -euo pipefail

# dasel is required by the script under test, which parses the TOML fixture
# with the real dasel rather than a mock. Checking it here, in the library that
# needs it, keeps the repository runner free of any one suite's dependencies:
# a missing dasel is named once, up front, instead of surfacing as an obscure
# failure in every run.
if ! command -v dasel >/dev/null 2>&1; then
    echo "common.sh: dasel is required but was not found on PATH" >&2
    exit 1
fi

common_sh_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
skill_dir="$common_sh_dir"
mocks_bin="$skill_dir/mocks/bin"
repo_root="$(cd "$skill_dir/../.." && pwd -P)"
script_under_test="$repo_root/project-libraries/update-libraries.sh"

# --- state ---------------------------------------------------------------

workspace=""
mock_log_dir=""
list_file=""
test_failures=0
test_name="${0##*/}"

script_stdout=""
script_stderr=""
script_output=""
script_exit=0

# --- teardown ------------------------------------------------------------

# Remove every temporary path the library created. Registered once; the
# workspace globals are re-pointed by setup_workspace, so the trap always sees
# the current values.
cleanup() {
    local path
    for path in "${created_tmpdirs[@]:-}"; do
        [[ -n "$path" ]] && rm -rf "$path"
    done
    for path in "${created_files[@]:-}"; do
        [[ -n "$path" ]] && rm -f "$path"
    done
}
created_tmpdirs=()
created_files=()
trap cleanup EXIT

# Register a temporary directory for removal on exit.
track_tmpdir() {
    created_tmpdirs+=("$1")
}

# Register a temporary file for removal on exit.
track_file() {
    created_files+=("$1")
}

# --- workspace -----------------------------------------------------------

# Create a fresh temporary workspace and point the mock configuration at it.
setup_workspace() {
    if [[ -n "$workspace" ]]; then
        rm -rf "$workspace"
    fi

    workspace="$(mktemp -d /tmp/project-libraries-test-XXXXXX)"
    track_tmpdir "$workspace"

    mock_log_dir="$(mktemp -d /tmp/project-libraries-test-log-XXXXXX)"
    track_tmpdir "$mock_log_dir"

    list_file="$workspace/indexed.json"
    printf '[]\n' >"$list_file"
    track_file "$list_file"

    # The ambient environment must not reach a result.
    unset MOCK_DMS_SCRAPE_FAIL || true
    # Prepended once, so a test that sets up a workspace per scenario does not
    # pile up duplicate PATH entries.
    if [[ "${PATH-}" != "$mocks_bin:"* ]]; then
        export PATH="$mocks_bin:$PATH"
    fi
    export MOCK_LOG_DIR="$mock_log_dir"
    export MOCK_DMS_LIST_FILE="$list_file"
}

# --- fixtures ------------------------------------------------------------

# Write a TOML fixture into the workspace and echo its path.
#   $1  fixture file name, relative to the workspace
#   $2  the fixture's content
write_toml() {
    local path="$workspace/$1"
    printf '%s\n' "$2" >"$path"
    track_file "$path"
    printf '%s\n' "$path"
}

# Create a directory inside the workspace and echo its path.
#   $1  directory path, relative to the workspace
make_subdir() {
    local path="$workspace/$1"
    mkdir -p "$path"
    printf '%s\n' "$path"
}

# Append a library to the indexed-list fixture, in the JSON shape the script
# under test reads from `docs-mcp-server list`. The fixture is only ever built
# by this function, so appending is a matter of inserting before the closing
# bracket.
#   $1  library name
#   $2  indexed status, e.g. indexed or failed (default "indexed")
set_indexed() {
    local entry
    entry=$(printf '{"name": "%s", "versions": [{"version": "1.0.0", "status": "%s"}]}' \
        "$1" "${2:-indexed}")
    local current
    current="$(cat "$list_file")"
    if [[ "$current" == "[]" ]]; then
        printf '[%s]\n' "$entry" >"$list_file"
    else
        printf '%s\n' "${current%]}, ${entry}]" >"$list_file"
    fi
}

# Configure the docs-mcp-server mock to fail the scrape of a library.
#   $1  library name
set_scrape_fail() {
    local csv="${MOCK_DMS_SCRAPE_FAIL:-}"
    if [[ -n "$csv" ]]; then
        MOCK_DMS_SCRAPE_FAIL="$csv,$1"
    else
        MOCK_DMS_SCRAPE_FAIL="$1"
    fi
    export MOCK_DMS_SCRAPE_FAIL
}

# --- running the script under test ---------------------------------------

# Point the suite at another script of this skill. The suite covers more than one
# script, and naming the target here keeps run_script's contract unchanged: it
# always runs whatever script_under_test holds. A name matching no script is
# reported at once, in the same spirit as the dasel check above, instead of
# surfacing as an obscure exit 127 from every run.
#   $1  script name, without the .sh suffix
use_script() {
    local candidate="$repo_root/project-libraries/$1.sh"
    if [[ ! -f "$candidate" ]]; then
        echo "common.sh: no such script of this skill: $1" >&2
        exit 1
    fi
    script_under_test="$candidate"
}

# Run the script under test from a directory, capturing its stdout, stderr and
# exit code. Always returns zero, so a failing run under test does not abort the
# test that expects the failure.
#   $1  the directory the script runs from
#   $@  arguments handed to the script under test
run_script_from() {
    local run_dir="$1"
    shift
    local stdout_file stderr_file
    stdout_file="$(mktemp /tmp/project-libraries-test-stdout-XXXXXX)"
    stderr_file="$(mktemp /tmp/project-libraries-test-stderr-XXXXXX)"
    track_file "$stdout_file"
    track_file "$stderr_file"

    script_exit=0
    (
        cd "$run_dir"
        "$script_under_test" "$@"
    ) >"$stdout_file" 2>"$stderr_file" || script_exit=$?

    # script_stdout and script_output are read by the tests that source this
    # library, which shellcheck cannot see from here.
    # shellcheck disable=SC2034
    script_stdout="$(cat "$stdout_file")"
    script_stderr="$(cat "$stderr_file")"
    # shellcheck disable=SC2034
    script_output="$(cat "$stdout_file" "$stderr_file")"
    return 0
}

# Run the script under test inside the workspace. The capture is run_script_from's;
# the workspace is the directory the script runs from.
#   $@  arguments handed to the script under test
run_script() {
    run_script_from "$workspace" "$@"
}

# --- assertions ----------------------------------------------------------

# Report a failed assertion and count it.
fail_assertion() {
    test_failures=$((test_failures + 1))
    printf 'FAIL: %s\n' "$1" >&2
}

# Report a passed assertion.
pass_assertion() {
    printf 'ok: %s\n' "$1"
}

assert_contains() {
    local haystack="$1"
    local needle="$2"
    local description="$3"
    if [[ "$haystack" == *"$needle"* ]]; then
        pass_assertion "$description"
    else
        fail_assertion "$description"
        printf '       expected to contain: %s\n       in: %s\n' "$needle" "$haystack" >&2
    fi
}

assert_not_contains() {
    local haystack="$1"
    local needle="$2"
    local description="$3"
    if [[ "$haystack" != *"$needle"* ]]; then
        pass_assertion "$description"
    else
        fail_assertion "$description"
        printf '       expected not to contain: %s\n       in: %s\n' "$needle" "$haystack" >&2
    fi
}

assert_eq() {
    local actual="$1"
    local expected="$2"
    local description="$3"
    if [[ "$actual" == "$expected" ]]; then
        pass_assertion "$description"
    else
        fail_assertion "$description"
        printf '       expected: %s\n       actual:   %s\n' "$expected" "$actual" >&2
    fi
}

# Assert that a mock log file carries a line matching a basic regular
# expression. An absent log file is a failure in its own right: it means the
# mock was never reached, which is how a run served by a real tool would look.
assert_log_contains() {
    local log_file="$1"
    local pattern="$2"
    local description="$3"
    if [[ ! -f "$log_file" ]]; then
        fail_assertion "$description"
        printf '       no such log file: %s\n' "$log_file" >&2
        return
    fi
    if grep -Eq -- "$pattern" "$log_file"; then
        pass_assertion "$description"
    else
        fail_assertion "$description"
        printf '       expected a line matching: %s\n       in: %s\n' "$pattern" "$(cat "$log_file")" >&2
    fi
}

# Assert the exit code of the most recent run_script call.
assert_exit() {
    local expected="$1"
    local description="$2"
    if [[ "$script_exit" -eq "$expected" ]]; then
        pass_assertion "$description"
    else
        fail_assertion "$description"
        printf '       expected exit: %s\n       actual exit: %s\n' "$expected" "$script_exit" >&2
        printf '       stderr: %s\n' "$script_stderr" >&2
    fi
}

# --- finishing -----------------------------------------------------------

# Report the failure count and exit non-zero when any assertion failed.
finish() {
    if [[ "$test_failures" -gt 0 ]]; then
        printf '%s: %d assertion(s) failed\n' "$test_name" "$test_failures" >&2
        exit 1
    fi
    exit 0
}