#!/usr/bin/env bash
# test_only_flag.sh — --only coverage for
# docs-mcp-server-crates/update-crate-docs.sh.
#
# Requirements (external commands):
#   Preinstalled (present on most Linux/macOS by default):
#     - cat           (reading the mock log)
#     - grep          (picking the std scrape line out of the mock log)
#   Not preinstalled (must be installed separately):
#     - jq            (building the indexed-libraries fixture)
#
# Covers the --only flag:
#
#   - only the listed crates are scraped, over a workspace that also holds a
#     crate directory that was not listed;
#   - surrounding whitespace in the comma-separated list is trimmed;
#   - a requested crate that has no doc directory produces a warning naming it,
#     and the run continues;
#   - std is indexed only when it is among the listed names, since it is not a
#     crate directory under target/doc/ and would otherwise be indexed whatever
#     the filter said;
#   - a crate whose indexed status is "failed" is not rescraped with --replace
#     when --only is given, since --only does not assume --replace.
#
# Note that --only turns std indexing off unless "std" is listed, which is what
# the std scenarios below pin.

set -euo pipefail

# shellcheck source-path=SCRIPTDIR
# shellcheck source=common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

# Print the std scrape line of the docs-mcp-server log.
std_scrape_line() {
    grep '^scrape cargo_crates__std ' "$mock_log_dir/docs-mcp-server.log" || true
}

# --- only the listed crates are scraped ------------------------------------

setup_workspace
add_crate tokio 1.40.0 2048
add_crate serde 1.0.1 512
add_crate hyper 0.14.0 256
run_script --skip-build -v --only tokio,serde
assert_exit 0 "the filtered run succeeds"
assert_log_contains "$mock_log_dir/docs-mcp-server.log" '^scrape cargo_crates__tokio ' \
    "a listed crate is scraped"
assert_log_contains "$mock_log_dir/docs-mcp-server.log" '^scrape cargo_crates__serde ' \
    "the second listed crate is scraped"
assert_not_contains "$(cat "$mock_log_dir/docs-mcp-server.log")" "cargo_crates__hyper" \
    "an unlisted crate directory is not scraped"
assert_not_contains "$script_stderr" "Warning" \
    "no warning is printed when every listed crate has a doc directory"
assert_contains "$script_stdout" "Crates total: 2," \
    "the crate count reflects the filtered set"

# --- whitespace in the list is trimmed -------------------------------------

setup_workspace
add_crate tokio 1.40.0 2048
add_crate serde 1.0.1 512
add_crate hyper 0.14.0 256
run_script --skip-build -v --only ' tokio , serde '
assert_exit 0 "the run with a padded list succeeds"
assert_log_contains "$mock_log_dir/docs-mcp-server.log" '^scrape cargo_crates__tokio ' \
    "a name padded with whitespace is still matched"
assert_log_contains "$mock_log_dir/docs-mcp-server.log" '^scrape cargo_crates__serde ' \
    "a name padded with whitespace is still matched"
assert_not_contains "$(cat "$mock_log_dir/docs-mcp-server.log")" "cargo_crates__hyper" \
    "the unlisted crate is still ignored"
assert_not_contains "$script_stderr" "Warning" \
    "trimming the list produces no spurious missing-crate warning"

# --- a requested crate without a doc directory -----------------------------

setup_workspace
add_crate tokio 1.40.0 2048
run_script --skip-build -v --only tokio,nonexistent
assert_exit 0 "the run continues past a requested crate without a doc directory"
assert_contains "$script_stderr" 'Warning: crate "nonexistent" (--only) has no doc directory under' \
    "a warning names the crate that has no doc directory"
assert_contains "$script_stderr" "$docs_path" \
    "the warning names the directory it looked in"
assert_log_contains "$mock_log_dir/docs-mcp-server.log" '^scrape cargo_crates__tokio ' \
    "the crates that do have a doc directory are still scraped"

# --- std is indexed only when listed ---------------------------------------

setup_workspace
add_crate tokio 1.40.0 2048
add_std_fixture 1.83.0 8192
run_script --skip-build -v --only tokio
assert_exit 0 "the run without std in the list succeeds"
assert_eq "$(std_scrape_line)" "" \
    "std is not indexed when it is not among the listed names"

setup_workspace
add_crate tokio 1.40.0 2048
add_std_fixture 1.83.0 8192
run_script --skip-build -v --only tokio,std
assert_exit 0 "the run with std in the list succeeds"
assert_log_contains "$mock_log_dir/docs-mcp-server.log" '^scrape cargo_crates__std ' \
    "std is indexed when it is among the listed names"

# --- --only does not assume --replace for a failed crate -------------------

setup_workspace
add_crate tokio 1.40.0 2048
set_indexed tokio 1.40.0 failed
run_script --skip-build -v --only tokio
assert_exit 0 "the --only run succeeds"
assert_log_contains "$mock_log_dir/docs-mcp-server.log" '^scrape cargo_crates__tokio ' \
    "the listed crate is scraped"
assert_not_contains "$(cat "$mock_log_dir/docs-mcp-server.log")" "--replace" \
    "--only does not add --replace even when the indexed status is failed"

finish