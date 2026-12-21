#!/usr/bin/env bash
# update-crate-docs.sh — generate HTML docs for every crate in the workspace and index them into the docs-mcp-server document store.
#
# Requirements (external commands):
#   Preinstalled (present on most Linux/macOS by default):
#     - du            (disk usage in KiB, for the size estimate)
#     - realpath      (resolving the rust-docs symlinks)
#   Not preinstalled (must be installed separately):
#     - jq            JSON parsing
#     - cargo         (build step)
#     - rustc         (locating the std docs; optional, RUST_DOCS_DIR overrides)
#     - docs-mcp-server  the tool that indexes the docs

set -euo pipefail

# Print usage and a detailed description of what the script does
usage() {
    cat <<'EOF'
update-crate-docs.sh — generate HTML docs for every crate in the workspace
and index them into the docs-mcp-server document store.

Usage:
  update-crate-docs.sh [--skip-build] [--only crate1,crate2,...] [-v | --verbose]
  [-- docs-mcp-server flags...]

Arguments:
  --only crate1,crate2,...
      Comma-separated list of crate names. Only the listed crates are
      indexed; every other crate directory under target/doc/ is ignored.
      The standard library (std) is indexed only when "std" is among the
      listed names. The listed crates are scraped regardless of their indexed
      status (an already-indexed crate reports "already exists" and is treated
      as success; --replace is not assumed — pass it after -- to force a
      re-index).
  --skip-build
      Skip the `cargo doc` generation step and index whatever HTML crate
      directories already exist in <root>/target/doc/. Useful for re-running
      only the docs-mcp-server scrape step (e.g. with different flags) without
      rebuilding the docs.
  --
      Delimiter. Everything after it is passed verbatim as extra flags to
      every `docs-mcp-server scrape` invocation (see below).
  -v, --verbose
      Repeatable (also accepted as -vv and -vvv). Controls output verbosity. The default level
      (none) reports only newly-scraped crates: a "[<n>/<total>] Scraped <crate>:<version>
      (<size>), took <duration>" line is printed for each crate that was not already indexed, and
      a crate that is already indexed produces no output at all. At -v and above every crate is
      reported, whether newly scraped or already indexed, and with -v a "Scraping <crate>:<version>"
      line (carrying the count) is shown before each scrape:
        (none)  only newly-scraped crates are reported; already-indexed crates print nothing;
                cargo doc and docs-mcp-server receive --quiet
        -v      every crate is reported; the script's progress messages are shown
        -vv     normal output of the commands run is shown
        -vvv    the commands receive --verbose (debug output)
  -h, --help
      Show this help and exit.

docs-mcp-server flags (after --):
  Forwarded unchanged to each per-crate
  `docs-mcp-server scrape cargo_crates__<crate> file://<root>/target/doc/<crate> --version <ver> ...` call.
  Examples:
    --replace        Rebuild a library version that already exists
    --quiet          Disable all logging except errors
    --verbose        Enable verbose (debug) logging
    --max-pages N    Limit the number of pages scraped per crate
    --store-path P   Use a custom document store directory

Environment:
  SCRAPE_RATE_KB_PER_S
      Scrape rate in KB/s used for the time estimate (default: 20).
  RUST_DOCS_DIR
      Path to the rust-docs HTML directory (the one containing std/, core/,
      alloc/, ...). When unset, that directory is located via
      `rustc --print sysroot`/share/doc/rust/html. Set it when rustc is not on
      PATH or the docs live outside the toolchain sysroot. When std cannot be
      located, indexing it is skipped.

What the script does:
  1. Finds the project root by walking up from the current directory looking
     for flake.nix, shell.nix, Cargo.toml or .git (falls back to the current
     directory if none is found).
  2. Refuses to run if CARGO_TARGET_DIR is set: both the build step (cargo
     doc output) and the scrape step (docs-mcp-server input) rely on the
     fixed <root>/target/doc/ path.
  3. Generates HTML docs (unless --skip-build) with the default stable
     toolchain:
       cargo doc --workspace --all-features --document-private-items
     This writes a directory per crate (the workspace members and all
     their dependencies) to <root>/target/doc/<crate>/.
  4. Creates <root>/target/doc/ if missing (cargo doc does not create it
     when build artifacts already exist).
  5. For every crate directory under <root>/target/doc/ containing an
     index.html (level 1, no recursion; only the crates named by --only when
     it is given):
       - derives the crate name from the directory name (tokio -> tokio)
       - reads the version from the <span class="version">…</span> element
         in its index.html
       - indexes it (a scrape failing with "already exists" is treated as
         success: that crate version is already indexed; a crate version whose
         indexed status is "failed" is rescraped with --replace, and a message
         saying why the rescrape happens is printed)
           DOCS_MCP_SCRAPER_SECURITY_FILE_ACCESS_ALLOWED_ROOTS=<root>/target/doc \
           docs-mcp-server scrape cargo_crates__<crate> file://<root>/target/doc/<crate> \
               --version <ver> --exclude-pattern '/^$/' <flags after ->
  6. Indexes the Rust standard library (std) from the rust-docs component under
     the name cargo_crates__std, independently of the workspace crates. The
     rust-docs HTML directory is located via RUST_DOCS_DIR or
     `rustc --print sysroot`/share/doc/rust/html; when it cannot be found (the
     rust-docs component is not installed), indexing std is skipped. The std
     directory is indexed with its symlinks resolved, since a toolchain may
     expose the docs through a symlink farm and the scraper matches the allowed
     roots against the resolved path. Its size and its estimated scrape time
     are part of the summary line printed before the scrape loop.
EOF
}

# Parse args: script flags before `--`, docs-mcp-server flags after it
# (e.g. update-crate-docs.sh --skip-build -v -- --dry-run)
skip_build=0
verbose=0
only_names=""
# Whether to index the standard library: on by default; --only turns it off
# unless "std" is among the requested names (see the --only block below).
std_wanted=1
docs_mcp_flags=()
while [[ $# -gt 0 ]]; do
    case "$1" in
    --)
        shift
        docs_mcp_flags=("$@")
        break
        ;;
    --only)
        [[ $# -ge 2 ]] || {
            echo "Error: --only requires a comma-separated list of crate names" >&2
            exit 1
        }
        only_names="$2"
        shift 2
        ;;
    --skip-build)
        skip_build=1
        shift
        ;;
    -v | -vv | -vvv)
        verbose=$((verbose + ${#1} - 1))
        shift
        ;;
    --verbose)
        verbose=$((verbose + 1))
        shift
        ;;
    -h | --help)
        usage
        exit 0
        ;;
    *)
        echo "Error: unknown flag: $1 (see --help)" >&2
        exit 1
        ;;
    esac
done

# 0-1: --quiet, 2: normal output, 3+: --verbose
if [[ "$verbose" -ge 3 ]]; then
    verbosity_args=(--verbose)
elif [[ "$verbose" -ge 2 ]]; then
    verbosity_args=()
else
    verbosity_args=(--quiet)
fi

# Markers that identify a project root
root_candidates=(flake.nix shell.nix Cargo.toml .git)

# Resolve project root (directory containing one of root_candidates,
# walking up from the current directory; defaults to pwd if / is reached).
find_project_root() {
    local dir candidate
    dir="$(pwd)"
    while [[ "$dir" != "/" ]]; do
        for candidate in "${root_candidates[@]}"; do
            if [[ -e "$dir/$candidate" ]]; then
                printf '%s\n' "$dir"
                return 0
            fi
        done
        dir="$(dirname "$dir")"
    done
    printf '%s\n' "$(pwd)"
}

root="$(find_project_root)"

# The docs path is fixed to <root>/target/doc
if [[ -n "${CARGO_TARGET_DIR:-}" ]]; then
    echo "Error: CARGO_TARGET_DIR is not supported (currently: ${CARGO_TARGET_DIR})" >&2
    exit 1
fi

docs_path="${root}/target/doc"

# Scrape rate: scrape time tracks page count (~2-2.6 docs/s), so the byte rate varies with
# docs-per-MB (libc: 264 KB/s at 17 docs/MB; doc-dense itertools: 21 KB/s at 115 docs/MB).
# 20 is the doc-dense worst case, so the estimate errs on the safe side. Overridable from
# the environment.
: "${SCRAPE_RATE_KB_PER_S:=20}"
[[ $SCRAPE_RATE_KB_PER_S =~ ^[1-9][0-9]*$ ]] || {
    echo "Error: SCRAPE_RATE_KB_PER_S must be a positive integer (got: ${SCRAPE_RATE_KB_PER_S})" >&2
    exit 1
}
readonly SCRAPE_RATE_KB_PER_S

# `cargo doc` does not create doc/ if build artifacts already exist
mkdir -p "${docs_path}"

# Generate HTML docs with the default stable toolchain
if [[ "$skip_build" -eq 0 ]]; then
    cd "$root"
    cargo "${verbosity_args[@]}" doc --workspace --all-features --document-private-items
fi

# Format bytes as human-readable size
format_size() {
    local bytes=$1
    if ((bytes >= 1073741824)); then
        awk "BEGIN {printf \"%.1f GB\", $bytes/1073741824}"
    elif ((bytes >= 1048576)); then
        awk "BEGIN {printf \"%.1f MB\", $bytes/1048576}"
    elif ((bytes >= 1024)); then
        awk "BEGIN {printf \"%.1f KB\", $bytes/1024}"
    else
        echo "${bytes} B"
    fi
}

# Format a duration in seconds as e.g. "1h 23m 45s" (zero units omitted)
format_duration() {
    local seconds=$1
    local h=$((seconds / 3600))
    local m=$((seconds % 3600 / 60))
    local s=$((seconds % 60))
    local parts=()
    if ((h > 0)); then parts+=("${h}h"); fi
    if ((m > 0)); then parts+=("${m}m"); fi
    parts+=("${s}s")
    local IFS=' '
    printf '%s\n' "${parts[*]}"
}

# Extract the version from a rustdoc index.html: the text of the first
# <span class="version">…</span> element. Prints nothing when the element is
# absent; grep's non-zero exit is swallowed so `set -e` does not abort.
extract_version() {
    grep -o '<span class="version">[^<]*</span>' "$1" | head -n1 |
        sed -e 's/<span class="version">//' -e 's/<\/span>//' || true
}

# Print the directory the documents of a rustdoc tree really live in. A nix
# toolchain exposes the rust docs through a symlink farm: the tree under the
# sysroot holds symlinks into the rust-docs store path. The scraper resolves
# symlinks before applying the allowed roots, so a farm directory is rejected
# with "outside the configured allowed roots", and `du` measures the symlinks
# instead of the documents. Resolving the tree's index.html yields the store
# path; a tree that holds no symlinks (rustup, the official tarballs) resolves
# to itself.
resolve_doc_dir() {
    local dir="${1%/}" resolved
    resolved="$(realpath "${dir}/index.html" 2>/dev/null)" || resolved=""
    if [[ -n "$resolved" ]]; then
        dirname "$resolved"
    else
        printf '%s\n' "$dir"
    fi
}

# Scrape one library's HTML doc directory into the docs-mcp-server store and
# report the result. Shared by the workspace crates and the standard library,
# so the scrape/report logic exists once.
#   $1  library name (the part after cargo_crates__, e.g. tokio or std)
#   $2  doc directory (the directory containing index.html)
#   $3  directory the scraper may access, i.e. the value of
#       DOCS_MCP_SCRAPER_SECURITY_FILE_ACCESS_ALLOWED_ROOTS
#   $4  count prefix printed before the report lines ("" for none, as for std)
# A scrape failing with "already exists" means the version is already indexed
# and is treated as success. Returns non-zero only on a real failure or a
# missing version.
scrape_library() {
    local lib_name="$1"
    local doc_dir="${2%/}"
    local allowed_roots="$3"
    local count_prefix="$4"
    local version size
    version="$(extract_version "${doc_dir}/index.html")"
    size=$(du -sk "$doc_dir" | awk '{print $1}')

    if [[ -z "$version" ]]; then
        [[ -n "$count_prefix" ]] && printf '%s\n' "$count_prefix"
        echo "Error: no version found in ${doc_dir}/index.html" >&2
        return 1
    fi

    if [[ "$verbose" -ge 1 ]]; then
        printf '%s' "$count_prefix"
        printf 'Scraping %s:%s (%s)\n' "$lib_name" "$version" "$(format_size $((size * 1024)))"
    fi

    # A version whose indexed status is "failed" is rescraped with --replace,
    # and the reason for the rescrape is printed. This only happens without
    # --only: with --only, --replace is not assumed (see the --only help), so a
    # failed status does not trigger a rescrape.
    local rescrape_flags=()
    if [[ -z "$only_names" ]] &&
        is_indexed "cargo_crates__${lib_name}:${version}" &&
        [[ "${indexed_status[cargo_crates__${lib_name}:${version}]}" == "failed" ]]; then
        rescrape_flags=(--replace)
        if [[ "$verbose" -ge 1 ]]; then
            printf 'Rescraping %s:%s (%s), the indexed status is "failed"\n' \
                "$lib_name" "$version" "$(format_size $((size * 1024)))"
        else
            printf '%s' "$count_prefix"
            printf 'Rescraping %s:%s (%s), the indexed status is "failed"\n' \
                "$lib_name" "$version" "$(format_size $((size * 1024)))"
        fi
    fi

    local started rc output seconds
    started=$SECONDS
    rc=0
    output=$(DOCS_MCP_SCRAPER_SECURITY_FILE_ACCESS_ALLOWED_ROOTS="$allowed_roots" \
        docs-mcp-server \
        scrape \
        "cargo_crates__${lib_name}" \
        "file://${doc_dir}" \
        --version \
        "$version" \
        --exclude-pattern '/^$/' \
        "${verbosity_args[@]}" \
        "${rescrape_flags[@]}" \
        "${docs_mcp_flags[@]}" 2>&1) || rc=$?
    seconds=$((SECONDS - started))

    if [[ "$rc" -ne 0 && "$output" != *"already exists"* ]]; then
        # Real failure: flush the buffered count prefix (if not already shown)
        # to terminate the line, then the error.
        if [[ -n "$count_prefix" ]]; then
            [[ "$verbose" -ge 1 ]] || printf '%s' "$count_prefix"
            printf '\n'
        fi
        printf '%s\n' "$output" >&2
        echo "Error: failed to scrape ${lib_name}" >&2
        return 1
    fi

    # At -vv and above the captured output is shown whatever the exit status:
    # an "already exists" result is a success for the script, but its output is
    # still reported at this verbosity.
    if [[ "$verbose" -ge 2 && -n "$output" ]]; then
        printf '%s\n' "$output"
    fi

    # At verbosity 0 only newly-scraped libraries are reported: an "already
    # exists" result (rc != 0) means the version is already indexed and is not
    # new, so it produces no output at all.
    if [[ "$verbose" -eq 0 && "$rc" -ne 0 ]]; then
        return 0
    fi

    # Flush the buffered count prefix (if not already shown) and print the
    # Scraped line.
    [[ "$verbose" -ge 1 ]] || printf '%s' "$count_prefix"
    echo "Scraped ${lib_name}:${version} ($(format_size $((size * 1024)))), took $(format_duration "$seconds")"
    return 0
}

# Index every crate doc directory (level 1 only, no recursion; dir may not
# exist). A crate is a directory containing an index.html.
# A scrape failing with "already exists" means the crate version is already
# indexed: treat it as success and move on.
shopt -s nullglob
doc_dirs=("${docs_path}/"*/)
shopt -u nullglob

# Keep only the crate directories named by --only (comma-separated list)
if [[ -n "$only_names" ]]; then
    declare -A wanted=()
    IFS=',' read -ra only_list <<<"$only_names"
    for n in "${only_list[@]}"; do
        # Trim surrounding whitespace
        n="${n#"${n%%[![:space:]]*}"}"
        n="${n%"${n##*[![:space:]]}"}"
        [[ -n "$n" ]] && wanted["$n"]=1
    done
    filtered=()
    for d in "${doc_dirs[@]}"; do
        cn="$(basename "$d")"
        [[ -n "${wanted[$cn]:-}" ]] && filtered+=("$d")
    done
    doc_dirs=("${filtered[@]}")

    # std is not a crate directory under target/doc/; it is indexed by the
    # standard-library step below. With --only, std is indexed only when it is
    # explicitly requested.
    [[ -n "${wanted[std]:-}" ]] || std_wanted=0

    # Report requested names that have no doc directory under target/doc/
    # ("std" is skipped: it is handled by the standard-library step, not by a
    # crate directory).
    for n in "${!wanted[@]}"; do
        [[ "$n" == "std" ]] && continue
        found=0
        for d in "${doc_dirs[@]}"; do
            [[ "$(basename "$d")" == "$n" ]] && found=1 && break
        done
        ((found)) || echo "Warning: crate \"$n\" (--only) has no doc directory under ${docs_path}" >&2
    done
fi

# Locate the rust-docs HTML directory (the one that contains std/, core/,
# alloc/, ...) and resolve it to the directory the std documents really live
# in. std is not a workspace dependency, so it is not one of the crate
# directories above; it is indexed separately under the name cargo_crates__std.
# The HTML directory is located via:
#   1. $RUST_DOCS_DIR, when set -- for setups where rustc is not on PATH or the
#      docs live outside the sysroot (e.g. a nix toolchain, where rust-docs is a
#      separate store path);
#   2. otherwise `rustc --print sysroot`/share/doc/rust/html, the layout used by
#      rustup and the official Rust tarballs.
# When it cannot be located (the rust-docs component is not installed), a note
# is printed at verbosity 1 and above and the run continues.
#
# The location is resolved before the work estimation, so that the std
# directory is part of the size and the duration the summary line reports.
std_doc_dir=""
if [[ "$std_wanted" -eq 0 ]]; then
    : # --only was given without "std": the standard library is not indexed
elif [[ -n "${RUST_DOCS_DIR:-}" ]]; then
    if [[ -f "${RUST_DOCS_DIR}/std/index.html" ]]; then
        std_doc_dir="$(resolve_doc_dir "${RUST_DOCS_DIR}/std")"
    else
        echo "Warning: RUST_DOCS_DIR is set to ${RUST_DOCS_DIR}, but it has no std/index.html" >&2
    fi
elif command -v rustc >/dev/null 2>&1; then
    rust_sysroot="$(rustc --print sysroot 2>/dev/null || true)"
    if [[ -n "${rust_sysroot}" && -f "${rust_sysroot}/share/doc/rust/html/std/index.html" ]]; then
        std_doc_dir="$(resolve_doc_dir "${rust_sysroot}/share/doc/rust/html/std")"
    fi
fi

if [[ -z "$std_doc_dir" && "$std_wanted" -eq 1 && "$verbose" -ge 1 ]]; then
    echo "std docs not found; skipping. Install the rust-docs component (e.g. 'rustup component add rust-docs') or set RUST_DOCS_DIR to the rust-docs HTML directory." >&2
fi

# Get already-indexed crate:version pairs and their statuses from docs-mcp-server
# and load them into an associative set. Each lookup below is then O(1) instead
# of a linear grep over the whole list (which made the estimate O(n * M),
# ~O(n^2) when the number of indexed versions M is on the order of the number
# of doc files n).
indexed_crates=$(docs-mcp-server list --output json --quiet --no-logo 2>/dev/null |
    jq -r '.[] | .name as $n | .versions[] | "\($n):\(.version) \(.status)"' 2>/dev/null || true)

declare -A indexed=()
declare -A indexed_status=()
while read -r key status; do
    if [[ -n "$key" ]]; then
        indexed["$key"]=1
        indexed_status["$key"]="$status"
    fi
done <<<"$indexed_crates"

# Check if a crate:version is already indexed (O(1) set membership)
is_indexed() {
    [[ -n "${indexed[$1]:-}" ]]
}

total_crates=0
total_size=0
total_estimate_seconds=0
for d in "${doc_dirs[@]}"; do
    [[ -d "$d" && -f "$d/index.html" ]] || continue
    total_crates=$((total_crates + 1))
    size=$(du -sk "$d" | awk '{print $1}')
    total_size=$((total_size + size))
    cn="$(basename "$d")"
    cv="$(extract_version "${d}index.html")"
    if is_indexed "cargo_crates__${cn}:${cv}" && [[ "${indexed_status[cargo_crates__${cn}:${cv}]}" != "failed" ]]; then
        # Already indexed (and not failed): ~1s to check
        total_estimate_seconds=$((total_estimate_seconds + 1))
    else
        total_estimate_seconds=$((total_estimate_seconds + size / SCRAPE_RATE_KB_PER_S))
    fi
done

# The standard library is indexed on top of the workspace crates, so its
# directory is part of the work the summary line reports. It is counted in the
# size and in the estimated time, but not in the crate count: that count is
# the denominator of the [<n>/<total>] prefixes, and std carries no prefix.
if [[ -n "$std_doc_dir" ]]; then
    std_size=$(du -sk "$std_doc_dir" | awk '{print $1}')
    total_size=$((total_size + std_size))
    std_version="$(extract_version "${std_doc_dir}/index.html")"
    if is_indexed "cargo_crates__std:${std_version}" &&
        [[ "${indexed_status[cargo_crates__std:${std_version}]}" != "failed" ]]; then
        # Already indexed (and not failed): ~1s to check
        total_estimate_seconds=$((total_estimate_seconds + 1))
    else
        total_estimate_seconds=$((total_estimate_seconds + std_size / SCRAPE_RATE_KB_PER_S))
    fi
fi

echo "Crates total: ${total_crates}, total size: $(format_size $((total_size * 1024))), estimated time: ~$(format_duration "$total_estimate_seconds")"

scrape_index=0
for d in "${doc_dirs[@]}"; do
    [[ -d "$d" && -f "$d/index.html" ]] || continue
    scrape_index=$((scrape_index + 1))
    # The count prefix is buffered and printed only once a line follows it: at
    # verbosity 0 an already-indexed crate (scrape reports "already exists")
    # produces no output at all, so the prefix must not be printed before the
    # scrape result is known.
    count_prefix="[$scrape_index/$total_crates] "
    scrape_library "$(basename "$d")" "$d" "$docs_path" "$count_prefix" || true
done

# Index the Rust standard library. The directory was located and resolved
# before the work estimation; it is scraped last, after the workspace crates.
if [[ -n "${std_doc_dir}" ]]; then
    scrape_library "std" "$std_doc_dir" "$std_doc_dir" "" || true
fi
