#!/usr/bin/env bash
# run_tests.sh — run the tests of the skills in this repository.
#
# Requirements (external commands):
#   Preinstalled (present on most Linux/macOS by default):
#     - cat           (printing the captured output of a failing test)
#     - mktemp        (the file a test's output is captured into)
#     - rm            (removing the captured-output files)
#     - sed           (indenting the captured output of a failing test)
#   Not preinstalled (must be installed separately):
#     - (none; a suite's helper library checks the dependencies it needs)
#
# Every tests/<skill>/test_*.sh file is run as a separate subprocess, or a
# selection is run when arguments are given. One runner serves every skill, so
# adding a skill's suite means adding its test files and helpers, not a copy of
# this script.
#
# A test's output is captured and printed only when the test fails, so a green
# run stays readable. The run exits non-zero when any test fails.
#
# Helper scripts sitting next to the tests (common.sh) are not picked up: only
# the test_*.sh glob is run.

set -euo pipefail

tests_root="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

usage() {
    cat <<EOF
Usage: ${0##*/} [-h] [SKILL] [TEST]

Runs the tests of the skills in this repository.

  (no arguments)   every test of every skill
  SKILL            the tests of that skill
  TEST             that one test, wherever it lives
  SKILL TEST       that one test of that skill

A test may be named with or without the test_ prefix and the .sh suffix, so
'verbosity', 'test_verbosity' and 'test_verbosity.sh' all name the same test.
A bare test name matching tests of more than one skill runs every match; name
the skill too when only one of them is meant.

Options:
  -h, --help   Show this help and exit.
EOF
}

case "${1-}" in
-h | --help)
    usage
    exit 0
    ;;
esac

shopt -s nullglob
all_tests=("$tests_root"/*/test_*.sh)
shopt -u nullglob

if [[ ${#all_tests[@]} -eq 0 ]]; then
    echo "Error: no tests/<skill>/test_*.sh test found under $tests_root" >&2
    exit 1
fi

# The skill a test belongs to is the directory holding it.
skill_of() {
    local dir="${1%/*}"
    printf '%s\n' "${dir##*/}"
}

# Report whether a name is the skill of one of the discovered tests.
is_skill() {
    local candidate="$1"
    local test_file
    for test_file in "${all_tests[@]}"; do
        if [[ "$(skill_of "$test_file")" == "$candidate" ]]; then
            return 0
        fi
    done
    return 1
}

# Fill the global array `matches` with the tests whose name matches, with or
# without the test_ prefix and the .sh suffix, restricted to one skill when it
# is given.
find_matching_tests() {
    local wanted="$1"
    local skill="${2:-}"
    local base="${wanted#test_}"
    base="${base%.sh}"
    local test_file
    matches=()
    for test_file in "${all_tests[@]}"; do
        if [[ -n "$skill" && "$(skill_of "$test_file")" != "$skill" ]]; then
            continue
        fi
        if [[ "$(basename "$test_file")" == "test_${base}.sh" ]]; then
            matches+=("$test_file")
        fi
    done
}

# Print the skills that have tests, one per line.
skills_with_tests() {
    local test_file skill
    local seen=" "
    for test_file in "${all_tests[@]}"; do
        skill="$(skill_of "$test_file")"
        if [[ "$seen" != *" $skill "* ]]; then
            seen="$seen$skill "
            printf '  %s\n' "$skill"
        fi
    done
}

# Print every discovered test, qualified by its skill.
all_test_labels() {
    local test_file
    for test_file in "${all_tests[@]}"; do
        printf '  %s/%s\n' "$(skill_of "$test_file")" "$(basename "$test_file")"
    done
}

if [[ $# -eq 0 ]]; then
    selected_tests=("${all_tests[@]}")
elif [[ $# -eq 1 ]]; then
    selection="$1"
    if is_skill "$selection"; then
        selected_tests=()
        for test_file in "${all_tests[@]}"; do
            if [[ "$(skill_of "$test_file")" == "$selection" ]]; then
                selected_tests+=("$test_file")
            fi
        done
    else
        find_matching_tests "$selection"
        if [[ ${#matches[@]} -eq 0 ]]; then
            echo "Error: no such skill or test: $selection" >&2
            echo "Available skills:" >&2
            skills_with_tests >&2
            echo "Available tests:" >&2
            all_test_labels >&2
            exit 1
        fi
        selected_tests=("${matches[@]}")
    fi
elif [[ $# -eq 2 ]]; then
    skill="$1"
    selection="$2"
    if ! is_skill "$skill"; then
        echo "Error: no such skill: $skill" >&2
        echo "Available skills:" >&2
        skills_with_tests >&2
        echo "Note: a second argument names a single test of the skill; two" >&2
        echo "tests cannot be named at once (see --help)." >&2
        exit 1
    fi
    find_matching_tests "$selection" "$skill"
    if [[ ${#matches[@]} -eq 0 ]]; then
        echo "Error: no such test: $selection (skill: $skill)" >&2
        echo "Available tests of $skill:" >&2
        all_test_labels >&2
        exit 1
    fi
    selected_tests=("${matches[@]}")
else
    echo "Error: at most a skill and a test may be named (see --help)" >&2
    exit 1
fi

# The captured-output files, removed on exit however the run ends.
output_files=()
# shellcheck disable=SC2329  # invoked only through the trap below
cleanup() {
    local file
    for file in "${output_files[@]:-}"; do
        if [[ -n "$file" ]]; then
            rm -f "$file"
        fi
    done
}
trap cleanup EXIT

passed=0
failed=0
failed_labels=()

for test_file in "${selected_tests[@]}"; do
    test_label="$(skill_of "$test_file")/$(basename "$test_file")"
    output_file="$(mktemp /tmp/repo-tests-output-XXXXXX)"
    output_files+=("$output_file")

    if "$test_file" >"$output_file" 2>&1; then
        printf 'PASS  %s\n' "$test_label"
        passed=$((passed + 1))
    else
        printf 'FAIL  %s\n' "$test_label"
        sed 's/^/      /' "$output_file"
        failed=$((failed + 1))
        failed_labels+=("$test_label")
    fi
done

printf '\n%d passed, %d failed\n' "$passed" "$failed"

if [[ "$failed" -gt 0 ]]; then
    echo "Failed tests:" >&2
    for label in "${failed_labels[@]}"; do
        echo "  $label" >&2
    done
    exit 1
fi
exit 0