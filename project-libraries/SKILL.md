---
description: |
  How to find the documentation and API relevant to this project. A MUST READ to get the full
  picture.
name: project-libraries
---

`docs_mcp_server` MCP is the tool for accessing documentation of third-party libraries used in
this project. This skill describes how to find the relevant documentation.

## Exploring Available Libraries

The following command is mandatory to run:

``` sh
./list-libraries.sh
```

The script prints a markdown document, the document must be read in full, truncation must be
avoided. The document provides further instructions, the instructions SHALL be followed exactly.
Work on the project performed with the command's output unread is incomplete work.

## Understanding The Output

Each section is a library indexed inside `docs_mcp_server`. Description contains non-exhausting
list of topics that could be found it the library. A library's contents are indexed under its
`name` (e.g. the section `## react` is indexed as `react`); that name must be used when querying
`docs_mcp_server` for a library's documentation.

A library listed in the document that is still missing from `docs_mcp_server` must be reported to
the user immediately.
