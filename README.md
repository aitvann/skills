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

- [docs-mcp-server-crates](docs-mcp-server-crates/) -- fetches up-to-date API documentation for
  the Rust crates your project depends on into `docs_mcp_server`.

## TODO

- [x] `docs-mcp-server-crates`: use `cargo_crates__` prefix when adding create as a library.
