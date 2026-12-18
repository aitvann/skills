---
description: |
  How to work with docs_mcp_server's crates documentation database: keeping it up-to-date with the
  project's dependencies and searching it for the API documentation of a crate. Intended for use
  whenever the API documentation of a crate used in the project is needed, and is mandatory right
  after adding new dependencies (crates) to the project (usually by running `cargo add` or editing
  Cargo.toml directly).
name: docs-mcp-server-crates
---

`docs_mcp_server` MCP is the tool for accessing documentation of crates used in this project. This
skill describes how to use it properly for accessing API documentation of Rust crates.

## Updating Documentation Database

Keeping the database in sync with the dependencies of the current workspace is the agent's task.
It is very important to keep the database up-to-date.

### When To Update

1.  `docs_mcp_server` has no documentation about a crate used in this project;
2.  The moment after adding new crates to the project (literally the very next command after
    `cargo add <crate_name>`);
3.  Whenever the need is unclear. The script is non-destructive, so running it never harms.

### When Not To Update

1.  The desired crate is not yet listed as a dependency in `Cargo.toml` (a workspace may hold
    several of them); adding it there comes first.

### Update Instructions

To update the database with up-to-date documentation the following snippet must be executed:

``` sh
./update-crate-docs.sh
```

The skill's script must be run directly, no need to read it first. It populates `docs_mcp_server`
with up-to-date docs for every crate dependency of the current workspace, and also indexes the Rust
standard library (`std`) from the rust-docs component whenever it can be located. The rust-docs
HTML directory is found via `rustc --print sysroot`/share/doc/rust/html, or via the `RUST_DOCS_DIR`
environment variable when rustc is not on PATH or the docs live outside the toolchain sysroot; when
it cannot be found, indexing `std` is skipped.

Redirecting its output must be avoided: the output is short and very informative. It prints a
`Scraped <crate>:<version> (<size>), took <duration>` line for every crate, whether newly scraped or
already indexed, the duration being the time that particular scrape took.

Documentation for a needed crate that is still missing from `docs_mcp_server` after the run must
be reported to the user immediately.

## Finding Relevant Documentation

Crates are indexed under the library name `cargo_crates__<crate>` (e.g. `cargo_crates__tokio` for
the crate `tokio`); that name must be used when querying `docs_mcp_server` for a crate's
documentation. The Rust standard library is indexed under `cargo_crates__std`, so `std` API
documentation is looked up with that same library name.
