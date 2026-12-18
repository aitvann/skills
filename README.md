# Skills

A collection of agent skills.

## Installation

One way of installing skills from this repository is with the [skills](https://www.skills.sh/)
CLI:

``` sh
skills add aitvann/skills
```

The available skills can be listed without installing them:

``` sh
skills add aitvann/skills --list
```

## Skills

- [docs-mcp-server-crates](docs-mcp-server-crates/) -- keeps the `docs_mcp_server` documentation
  database in sync with the project's Rust dependencies and the Rust standard library, and
  describes how to search it for a crate's API documentation.
- [project-libraries](project-libraries/) -- describes how to search the `docs_mcp_server`
  document store for the API documentation of the project's third-party libraries, which are
  listed in `docs-mcp-server-libraries.toml`.
- [shell-scripting](shell-scripting/) -- conventions for writing shell scripts.

## TODO

- [x] `docs-mcp-server-crates`: use `cargo_crates__` prefix when adding create as a library;
- [x] `docs-mcp-server-crates`: re-scrape failed crates;
- [x] `docs-mcp-server-crates`: let override `SCRAPE_RATE_KB_PER_S` from outside;
- [x] `docs-mcp-server-crates`: output elapsed scrape time for every crate;
- [x] `project-libraries`: remove descriptions, comments exist
- [x] `docs-mcp-server-crates`: add `std` crate for every project;
- [ ] `docs-mcp-server-crates`: parallel scrape (up to 3 at a time).
