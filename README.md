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

### [docs-mcp-server-crates](docs-mcp-server-crates/)

An agent that guesses a Rust crate's API from memory gets it wrong, and the risk is highest right
after a new dependency is added. This skill keeps a local documentation database in sync with the
workspace's crates, so the agent can look up the real, up-to-date API instead.

The `update-crate-docs.sh` script scrapes the documentation of every crate dependency, plus the
Rust standard library, into the `docs_mcp_server` store, where each crate is indexed under
`cargo_crates__<crate>`. The skill tells the agent when to run the script and how to query the
store.

### [project-libraries](project-libraries/)

Rust crates are not the only dependencies an agent needs documentation for. This skill covers the
project's third-party libraries in general, keeping their documentation available in the same
`docs_mcp_server` store.

The libraries are listed in `docs-mcp-server-libraries.toml`. The `update-libraries.sh` script
scrapes each library's documentation site into the store, and `list-libraries.sh` prints a markdown
inventory the agent reads to find the library it needs.

### [shell-scripting](shell-scripting/)

Shell scripts written by different agents drift apart: different shebangs, hardcoded temporary
paths, missing help flags. This skill defines the conventions every script in this repository
follows, so that scripts stay consistent and predictable.

The conventions cover the shebang line, temporary files, a dependencies comment block, a usage
help command, and variable naming. The skill is read in full before any script is written or
modified.

## TODO

- [x] `docs-mcp-server-crates`: use `cargo_crates__` prefix when adding create as a library;
- [x] `docs-mcp-server-crates`: re-scrape failed crates;
- [x] `docs-mcp-server-crates`: let override `SCRAPE_RATE_KB_PER_S` from outside;
- [x] `docs-mcp-server-crates`: output elapsed scrape time for every crate;
- [x] `docs-mcp-server-crates`: add `std` crate for every project;
- [ ] `docs-mcp-server-crates`: parallel scrape (up to 3 at a time).
