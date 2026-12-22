A collection of skills.

## Running The Test Suite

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

## Editing Checklist

- The section of README.md file listing skills must be kept in sync with the actual contents of
  this repository. Entries must be human readable: copying the `description` field from a skill's
  SKILL.md file word-to-word must be avoided in favor of rephrasing the entry.
- For every shell script keep a comment section in the top of it's requirements devised into two
  parts: executables that come preinstalled on most Linux/MacOS systems and those that often
  should be installed manually. Keep this sections in sync with the actual requirements of the
  script.

## Less Dependencies is Better

Fewer dependencies are better than more: every additional dependency is a burden on every machine
that runs the artifact, so the number of dependencies must be kept as small as possible. A tool
that is already commonly installed must be preferred over one that has to be installed manually,
and a single tool covering a whole class of tasks must be preferred over several tools each
covering a part of it.

Structured data processing illustrates both: `jq` must be preferred for JSON whenever it is
usable, since `jq` is much more commonly installed than `dasel`; and where `jq` is not usable
(e.g. TOML input) and `dasel` is required anyways, `dasel` must be used for everything, JSON
included, so that one dependency (`dasel`) is preferred over two (`dasel` and `jq`).
