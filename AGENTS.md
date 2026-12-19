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

## Memory

Notes that accumulate across sessions and must be available to future work. Each subsection
records one piece of operational knowledge about this repository, so that an agent starting cold
can act correctly without rediscovering it. Memory must be kept up-to-date with the real state of
things, and staleness must be avoided.

### Running the test suite

#### When to use

After modifying a script that has a suite under `tests/`, and before committing a change to one.
The suite is the fast, offline complement to the real-store verifications recorded below: it
replaces the external commands of the script under test with mocks and runs it inside a temporary
workspace, so the real `docs_mcp_server` store and the repository's own `target/` are never
touched.

#### How to use

One runner serves every skill: it discovers `tests/*/test_*.sh` and runs each test as a separate
subprocess, exiting non-zero when any test fails.

``` sh
./tests/run_tests.sh                                  # every test of every skill
./tests/run_tests.sh docs-mcp-server-crates           # one skill
./tests/run_tests.sh verbosity                        # one test
./tests/run_tests.sh docs-mcp-server-crates verbosity # one test of one skill
```

A test may be named with or without the `test_` prefix and the `.sh` suffix. A skill without tests
has no `tests/<skill>/` directory and contributes nothing to a run. Adding a skill's suite means
adding its `test_*.sh` files and helpers under `tests/<skill>/`; no runner is added, and helper
scripts sitting next to the tests are not run as tests, since only the `test_*.sh` glob is.

### Bug fixes follow RED-GREEN

#### When to use

When fixing a bug in a script that has a suite under `tests/`. The failing test is what pins the
bug down: a fix made without one leaves the bug free to regress unnoticed, and such work is
incomplete.

#### How to use

The fix proceeds in three steps:

1.  **RED** -- a test reproducing the bug is added first, under `tests/<skill>/`, either as an
    addition to an existing `test_*.sh` or as a new test file. It must fail against the unfixed
    script, and the failure must be the bug itself: the runner prints the captured output of a
    failing test, and the failing assertion must name the misbehavior. A test that passes before
    the fix reproduces nothing.
2.  **GREEN** -- the script is modified until the new test passes.
3.  The full suite of the skill must be green (see "Running the test suite" above) before the
    change is committed, so that the fix is confirmed not to have broken anything else.

### Testing `project-libraries/update-libraries.sh`

#### When to use

User is explicitly asking to test the skill against a real instance. Prefer local test suite
otherwise.

#### How to use

A throwaway library must be used instead of a real one, so that the real index is not clobbered (a
`--replace` run against a real library would replace its indexed documentation). The library must
be scraped with `--max-pages 1 --quiet` to keep the run fast, and must be removed from the store
afterwards, together with the throwaway TOML file. The snippet is run from the repository root:

``` sh
cat > /tmp/test-libs.toml <<'EOF'
[[libraries]]
name = "test-lib-pi"
description = "Test library"
url = "https://react.dev/reference/react"
EOF
./project-libraries/update-libraries.sh /tmp/test-libs.toml --only test-lib-pi -- --max-pages 1 --quiet
./project-libraries/update-libraries.sh /tmp/test-libs.toml -- --max-pages 1 --quiet
docs-mcp-server remove test-lib-pi
rm /tmp/test-libs.toml
```
