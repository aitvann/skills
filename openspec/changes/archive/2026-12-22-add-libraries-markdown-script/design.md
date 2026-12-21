# Design

## Context

See proposal.md — Why. The constraints that shape the approach:

- `docs-mcp-server-libraries.toml` is TOML, so `jq` cannot read it and `dasel` is
  mandatory. `AGENTS.md` then requires dasel to carry the rest of the pipeline too: one
  dependency is preferred over two.
- dasel's `plain` writer emits a scalar verbatim and rejects arrays ("plain can only
  represent scalar values"). It is also what `update-libraries.sh` uses to build
  line-per-entry TSV, which is exactly why `885c577` dropped `description`: a multiline
  value injected real newlines into that intermediate and shredded it.
- The installed dasel is 3.12.0, the same floor `update-libraries.sh` already declares
  for the `plain` writer.
- `tests/project-libraries/common.sh` pins `script_under_test` to `update-libraries.sh`
  and serves the real dasel, mocking only `docs-mcp-server`.

## Goals / Non-Goals

**Goals:**

- A document whose newlines are correct by construction, with no escaping step to get
  wrong.
- One added dependency, `dasel`, at the version the skill already requires.
- A test suite that can address both of the skill's scripts without duplicating the
  harness.

**Non-Goals:**

- No `--only`, no verbosity, no flag forwarding: the agent wants the whole inventory,
  and `update-libraries.sh` owns selection.
- No file output, no guidance prose, no `url` in the document.
- No change to `update-libraries.sh` beyond its help text.

## Decisions

### The document is assembled inside one dasel query

The query folds every entry into a single string with `reduce`, so the value reaching
`plain` is one scalar and its newlines are ordinary characters:

```
join("\n\n", ($root.libraries ?? [])
  .filter(has("name"))
  .reduce(join("\n\n", ["## " + name, (description ?? "").trim()]
                       .filter($this != "")),
          "", $acc == "" ? $this : $acc + "\n\n" + $this))
```

Each piece is load-bearing, and each was verified against dasel 3.12.0 and its indexed
docs:

| Piece | Role |
|---|---|
| `reduce` | folds the sections into one scalar; `plain` refuses arrays |
| `+` on strings | `"## " + name`; works inside an array literal passed to a call |
| `.trim()` | removes the newline TOML keeps before a closing `"""` |
| `.filter($this != "")` | drops the empty body, so a description-less entry is a bare heading |
| `?? ""` | a missing `description` is a hard error in `map({name, description})`, not a null |

**Alternatives rejected:**

- *dasel → JSON → jq.* The obvious pipeline, and the one that would have been natural
  without the dependency rule. Ruled out by `AGENTS.md`: TOML input makes dasel
  mandatory, and dasel must then carry the JSON hop as well.
- *Escape, then unescape in bash.* `description.replace("\n", "\\n")` does work, and
  `plain` would then emit one line per entry. But it round-trips through shell string
  handling for no gain, and a description containing a literal backslash would corrupt.
- *One entry per line, parsed in bash.* This is the shape that broke in `885c577`; it
  cannot carry a multiline value at all.

Two dasel affordances that look usable and are not: array `+` array ("could not add:
incompatible types"), and `|` inside an expression (the tokenizer rejects it). The title
cannot therefore be prepended inside the query by concatenating arrays; the shell prints
it.

### Static document text is a shell constant

The document's static text — the `# ` title line and the `No libraries available`
fallback — is defined as a constant at the top of the script rather than inline at its
use. The names are lowercase with underscores, per `shell-scripting/SKILL.md`: uppercase
is reserved there for variables arriving from the environment, and neither string does.
The title precedes the query's output, and the same shell-side branch prints the fallback
when the query yields nothing. Static document scaffolding belongs in readable shell
rather than inside a query string, and it keeps the query about data. The fallback needs
no second query: `reduce` hands back its `""` accumulator for an empty inventory, so the
document is captured and tested for emptiness before it is printed.

The `## ` heading prefix is not one of these constants. The query stays single-quoted to
keep dasel's `$root`, `$this` and `$acc` out of shell expansion, so a shell variable
cannot be interpolated into it without breaking those references.

### Entries are filtered on `has("name")` alone

`update-libraries.sh` requires `has("url") && has("name")`, because it scrapes. This
script lists: a name is the only key an agent can act on, and a url-less entry is still
a real library whose documentation may already be indexed. Requiring a url here would
hide libraries the agent could legitimately query.

### `common.sh` learns which script to run

A `use_script <name>` helper repoints `script_under_test` at
`project-libraries/<name>.sh`. The default stays `update-libraries.sh`, set when the
library is sourced, so the two existing test files are untouched. An explicit helper is
preferred over letting a test assign the global directly: the suite's convention is that
`common.sh` names what a test exercises.

No new mocks are needed. The script calls dasel — which the suite already runs for real,
since the TOML parsing under test is dasel's — and shell builtins. It never reaches
`docs-mcp-server`, so the existing `docs-mcp-server` mock and its fixtures stay
irrelevant rather than wrong.

## Risks / Trade-offs

- *A description containing a line that looks like a heading (`## foo`) breaks the
  document's structure.* → Accepted. Descriptions are prose the project writes about its
  own libraries; escaping markdown would corrupt legitimate content just as likely as it
  would fix malformed content.
- *The query is a dense one-liner in a shell script.* → Mitigated by keeping it in a
  single quoted assignment with a comment naming each piece, so a reader can map the
  query to the table above without re-deriving it.
- *dasel's `reduce`/`trim`/`filter`/`??` behavior is unversioned in the script's
  requirements comment, which names only the `plain` writer's 3.12.0 floor.* → The
  comment's dasel entry is updated to say the listing query relies on the same version,
  so the floor is stated once and not silently widened.
- *An empty inventory prints a bare title, which reads as a bug to an agent and leaves it
  to infer the answer.* → Mitigated: the script prints `No libraries available` in the
  title's place, so the agent is told rather than left to infer. Failing on an empty
  inventory was rejected — a valid-but-empty TOML is not an error.

## Migration Plan

Additive. The script is new, `update-libraries.sh`'s scrape behavior is untouched, and
the TOML file already carries `description` on both entries. Rollback is deleting the
script and reverting the documentation edits; nothing in the document store changes.

The documentation edits land with the script rather than after it, so the skill never
describes a procedure the repository cannot run.