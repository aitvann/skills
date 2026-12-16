Guidance for AI agents working in this repository.

Instructions from @CONTRIBUTING.md SHALL be followed very strictly.

## Self Referencing Skills

The skills published by this repository live at the repository root and are not installed into
`.agents/skills/`, so no advertisement of them reaches the agent automatically. Their `SKILL.md`
files are the authoritative description of the conventions of this repository and are part of the
instructions of every agent working here.

The reading of the following files is mandatory before the corresponding work starts, and the
front-matter `description` of a skill is no substitute for reading its `SKILL.md` in full:

- `shell-scripting/SKILL.md` -- the reading is required before writing a new shell script or
  modifying an existing one;
- `project-libraries/SKILL.md` -- the reading is required before looking up the API documentation
  of a third-party library in `docs_mcp_server`.

Work in one of these areas performed with the corresponding file unread is incomplete work: the
reading must be repeated until the file has actually been opened, and the conventions of the skill
must be applied to the artifact produced.

## Structured data processing

`jq` must be preferred for JSON processing whenever it is usable, since `jq` is much more commonly
installed than `dasel`. Where `jq` is not usable (e.g. TOML input) and `dasel` is required
anyways, `dasel` must be used for everything, JSON included: one dependency (`dasel`) must be
preferred over two (`dasel` and `jq`).

## Writing style

Applies to agent instructions.

Prose must describe the correct state of the artifact rather than commanding the reader.
Reader-addressed imperatives ("you must", "do not", bare imperatives) must be avoided in favor of
deontic "must be" with a gerund or verbal-noun subject (e.g. "modifying the backup must be
avoided" rather than "do not modify the backup").
