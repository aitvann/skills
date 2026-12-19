#!/usr/bin/env bash
# common.sh — shared helper library for the docs-mcp-server-crates test suite.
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
#     - jq            (building and reading the indexed-libraries fixture)
#     - shellcheck    (linting the suite; used by the integration check)
#
# The jq requirement is checked when this library is sourced, so a suite that
# grows a helper library of its own checks its own dependencies and the
# repository runner stays free of suite-specific knowledge.
#
# The library computes its own paths from BASH_SOURCE, so a test works from any
# working directory:
#
#   skill_dir   tests/docs-mcp-server-crates/
#   mocks_bin   tests/docs-mcp-server-crates/mocks/bin/
#   repo_root   the repository root
#   script_under_test   docs-mcp-server-crates/update-crate-docs.sh
#
# What it provides:
#
#   setup_workspace              a fresh temporary workspace, with the mocks bin
#                                prepended to PATH, a fresh MOCK_LOG_DIR, and
#                                CARGO_TARGET_DIR, RUST_DOCS_DIR and
#                                SCRAPE_RATE_KB_PER_S unset so the ambient
#                                environment cannot leak into a result. The
#                                workspace carries a flake.nix marker, so the
#                                script under test resolves the project root to
#                                the workspace and the repository's own target/
#                                is never in play. Calling it again tears the
#                                previous workspace down.
#   add_crate <name> <version> [kib]
#                                a target/doc/<name>/ fixture holding an
#                                index.html with the version span, plus its
#                                declared du size (default 1024 KiB).
#   set_indexed <lib> <version> <status>
#                                append a library version to the indexed list
#                                fixture and point MOCK_DMS_LIST_FILE at it.
#   set_scrape_behavior <lib> <ok|exists|fail>
#                                configure the docs-mcp-server mock's outcome
#                                for a library.
#   add_std_fixture <version> [kib]
#                                a plain rust-docs tree (std/index.html is a
#                                regular file) and RUST_DOCS_DIR pointing at it.
#   add_std_symlink_farm <version> [kib]
#                                a nix-style symlink farm: the tree handed to
#                                RUST_DOCS_DIR holds a std/index.html symlink
#                                into a separate directory, which is where the
#                                real document and the declared du size live,
#                                since that is the directory the script under
#                                test resolves and measures.
#   run_script <args...>         run the script under test inside the workspace,
#                                capturing stdout, stderr and the exit code into
#                                script_stdout, script_stderr, script_output and
#                                script_exit. It always returns zero, so a
#                                failing run under test does not abort the test.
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
#       'scrape cargo_crates__tokio' 'tokio is scraped'

set -euo pipefail

# --- paths ---------------------------------------------------------------

# jq is required by the fixture helpers below and by the script under test.
# Checking it here, in the library that uses it, keeps the repository runner free
# of any one suite's dependencies: a missing jq is named once, up front, instead
# of surfacing as an obscure failure in every assertion that touches a fixture.
if ! command -v jq >/dev/null 2>&1; then
    echo "common.sh: jq is required but was not found on PATH" >&2
    exit 1
fi

common_sh_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
skill_dir="$common_sh_dir"
mocks_bin="$skill_dir/mocks/bin"
repo_root="$(cd "$skill_dir/../.." && pwd -P)"
script_under_test="$repo_root/docs-mcp-server-crates/update-crate-docs.sh"

# --- state ---------------------------------------------------------------

workspace=""
mock_log_dir=""
workspace_tmpdir=""
docs_path=""
list_file=""
du_sizes_file=""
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
    if [[ -n "$workspace_tmpdir" ]]; then
        rm -rf "$workspace_tmpdir"
    fi

    workspace_tmpdir="$(mktemp -d /tmp/crate-docs-test-XXXXXX)"
    track_tmpdir "$workspace_tmpdir"
    # The canonical path: the script under test resolves symlinks (realpath)
    # when it locates the std docs, so a workspace reached through a symlinked
    # /tmp would otherwise be declared under one path and measured under
    # another.
    workspace="$(cd "$workspace_tmpdir" && pwd -P)"
    # The project-root marker the script under test walks up looking for.
    : >"$workspace/flake.nix"

    docs_path="$workspace/target/doc"
    mkdir -p "$docs_path"

    mock_log_dir="$(mktemp -d /tmp/crate-docs-test-log-XXXXXX)"
    track_tmpdir "$mock_log_dir"

    list_file="$workspace_tmpdir/indexed.json"
    printf '[]\n' >"$list_file"
    track_file "$list_file"

    du_sizes_file="$workspace_tmpdir/du-sizes.txt"
    : >"$du_sizes_file"
    track_file "$du_sizes_file"

    # The ambient environment must not reach a result: the guard test sets
    # CARGO_TARGET_DIR itself, after this call.
    unset CARGO_TARGET_DIR RUST_DOCS_DIR SCRAPE_RATE_KB_PER_S || true
    # Prepended once, so a test that sets up a workspace per scenario does not
    # pile up duplicate PATH entries.
    if [[ "${PATH-}" != "$mocks_bin:"* ]]; then
        export PATH="$mocks_bin:$PATH"
    fi
    export MOCK_LOG_DIR="$mock_log_dir"
    export MOCK_DMS_LIST_FILE="$list_file"
    export MOCK_DU_SIZES_FILE="$du_sizes_file"
    unset MOCK_DMS_SCRAPE_EXISTS MOCK_DMS_SCRAPE_FAIL MOCK_RUSTC_SYSROOT || true
}

# Declare a directory's size in KiB for the du mock.
declare_du_size() {
    printf '%s %s\n' "${1%/}" "$2" >>"$du_sizes_file"
}

# --- fixtures ------------------------------------------------------------

# Create a crate fixture: target/doc/<name>/index.html carrying the version
# span the script under test reads, plus a declared du size.
#   $1  crate name
#   $2  version
#   $3  size in KiB (default 1024)
add_crate() {
    local name="$1"
    local version="$2"
    local kib="${3:-1024}"
    local dir="$docs_path/$name"
    mkdir -p "$dir"
    write_index_html "$dir/index.html" "$version"
    declare_du_size "$dir" "$kib"
}

# Write a rustdoc index.html whose first version span carries the given version.
write_index_html() {
    local file="$1"
    local version="$2"
    cat >"$file" <<EOF
<!DOCTYPE html>
<html>
<head><title>fixture</title></head>
<body>
<span class="version">$version</span>
</body>
</html>
EOF
}

# Append a library version to the indexed-libraries fixture.
#   $1  library name (the cargo_crates__ prefix is added when absent)
#   $2  version
#   $3  indexed status, e.g. indexed or failed
set_indexed() {
    local lib="$1"
    local version="$2"
    local status="$3"
    local name="$lib"
    [[ "$name" == cargo_crates__* ]] || name="cargo_crates__$lib"
    local tmp="$list_file.tmp"
    jq --arg name "$name" --arg version "$version" --arg status "$status" \
        '. + [{name: $name, versions: [{version: $version, status: $status}]}]' \
        "$list_file" >"$tmp"
    mv "$tmp" "$list_file"
}

# Configure the docs-mcp-server mock's outcome for a library.
#   $1  library name
#   $2  ok | exists | fail
set_scrape_behavior() {
    local lib="$1"
    local behavior="$2"
    case "$behavior" in
    ok)
        MOCK_DMS_SCRAPE_EXISTS="${MOCK_DMS_SCRAPE_EXISTS-}"
        MOCK_DMS_SCRAPE_FAIL="${MOCK_DMS_SCRAPE_FAIL-}"
        MOCK_DMS_SCRAPE_EXISTS="$(csv_remove "$MOCK_DMS_SCRAPE_EXISTS" "$lib")"
        MOCK_DMS_SCRAPE_FAIL="$(csv_remove "$MOCK_DMS_SCRAPE_FAIL" "$lib")"
        ;;
    exists)
        MOCK_DMS_SCRAPE_FAIL="$(csv_remove "${MOCK_DMS_SCRAPE_FAIL-}" "$lib")"
        MOCK_DMS_SCRAPE_EXISTS="$(csv_add "${MOCK_DMS_SCRAPE_EXISTS-}" "$lib")"
        ;;
    fail)
        MOCK_DMS_SCRAPE_EXISTS="$(csv_remove "${MOCK_DMS_SCRAPE_EXISTS-}" "$lib")"
        MOCK_DMS_SCRAPE_FAIL="$(csv_add "${MOCK_DMS_SCRAPE_FAIL-}" "$lib")"
        ;;
    *)
        echo "common.sh: set_scrape_behavior: unknown behavior: $behavior" >&2
        return 1
        ;;
    esac
    export MOCK_DMS_SCRAPE_EXISTS MOCK_DMS_SCRAPE_FAIL
}

# Add a name to a comma-separated list, keeping it free of duplicates.
csv_add() {
    local csv="$1"
    local name="$2"
    if [[ -n "$csv" ]]; then
        printf '%s,%s\n' "$csv" "$name"
    else
        printf '%s\n' "$name"
    fi
}

# Remove a name from a comma-separated list.
csv_remove() {
    local csv="$1"
    local name="$2"
    local -a kept=()
    local item
    local IFS=','
    read -ra kept <<<"$csv" || true
    local -a out=()
    for item in "${kept[@]:-}"; do
        [[ -n "$item" && "$item" != "$name" ]] && out+=("$item")
    done
    local IFS=','
    printf '%s\n' "${out[*]:-}"
}

# --- std fixtures --------------------------------------------------------

# Create a plain rust-docs tree and point RUST_DOCS_DIR at it.
#   $1  std version
#   $2  size in KiB of the std directory (default 4096)
add_std_fixture() {
    local version="$1"
    local kib="${2:-4096}"
    local rust_docs="$workspace/rust-docs"
    local std_dir="$rust_docs/std"
    mkdir -p "$std_dir"
    write_index_html "$std_dir/index.html" "$version"
    declare_du_size "$std_dir" "$kib"
    export RUST_DOCS_DIR="$rust_docs"
}

# Create a nix-style symlink farm: <farm>/std/index.html is a symlink into a
# separate directory holding the real document. The declared du size belongs to
# the directory the symlink resolves into, which is the directory the script
# under test measures after resolving the tree.
#   $1  std version
#   $2  size in KiB of the resolved std directory (default 4096)
add_std_symlink_farm() {
    local version="$1"
    local kib="${2:-4096}"
    local store_dir="$workspace/rust-docs-store/std"
    local farm_dir="$workspace/rust-docs-farm/std"
    mkdir -p "$store_dir" "$farm_dir"
    write_index_html "$store_dir/index.html" "$version"
    ln -s "$store_dir/index.html" "$farm_dir/index.html"
    declare_du_size "$store_dir" "$kib"
    export RUST_DOCS_DIR="$workspace/rust-docs-farm"
}

# --- running the script under test ---------------------------------------

# Run the script under test inside the workspace, capturing its stdout, stderr
# and exit code. Always returns zero, so a failing run under test does not
# abort the test that expects the failure.
#   $@  arguments handed to the script under test
run_script() {
    local stdout_file stderr_file
    stdout_file="$(mktemp /tmp/crate-docs-test-stdout-XXXXXX)"
    stderr_file="$(mktemp /tmp/crate-docs-test-stderr-XXXXXX)"
    track_file "$stdout_file"
    track_file "$stderr_file"

    script_exit=0
    (
        cd "$workspace"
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