---
description: |
  How to find the API documentation of the project's third-party libraries in the docs_mcp_server
  document store. The skill's list-libraries.sh script prints the libraries and their descriptions.
  Intended for use whenever the API documentation of a third-party library is needed.
name: project-libraries
---

`docs_mcp_server` MCP is the tool for accessing documentation of third-party libraries used in
this project. This skill describes how to find the relevant documentation.

## Finding Relevant Documentation

The libraries of the project are listed in `docs-mcp-server-libraries.toml` at the project root.
Every entry carries the library's `name`, a `description` and the documentation `url`.

The listing of those libraries is obtained by running the skill's script and reading its output:

``` sh
./list-libraries.sh
```

The script prints a markdown document — a title, then one `## <name>` section per library with its
description underneath — and writes no file. It reads `docs-mcp-server-libraries.toml` from the
current directory, so it is run from the project root. The document carries no instructions of its
own, which leaves the guidance below as the only copy.

A library's documentation is indexed under its `name` (e.g. the entry `name = "react"` is indexed
as `react`); that name must be used when querying `docs_mcp_server` for a library's documentation.

Documentation for a needed library that is still missing from `docs_mcp_server` must be reported
to the user immediately.

