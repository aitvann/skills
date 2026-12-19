# repository-test-harness Specification

## Purpose

Defines the repository-wide structure and behavior of the shell-script test
harness: the `tests/` layout, the single runner that serves every skill, the
test isolation guarantees, and the mock mechanism that lets a script be tested
without its real external dependencies.

## Requirements

### Requirement: Repository test layout
The repository root SHALL contain a `tests/` directory. Every skill that has
tests SHALL have a `tests/<skill_name>/` directory holding that skill's tests
and helper scripts. Test files SHALL be named with a `test_` prefix so they
stay distinguishable from helper scripts.

#### Scenario: First skill suite present
- **WHEN** the repository is checked out after this change
- **THEN** `tests/run_tests.sh` exists, and `tests/docs-mcp-server-crates/`
  contains helper scripts, mock executables, and one or more `test_*.sh` files

#### Scenario: Helper scripts are not tests
- **WHEN** a helper script (e.g. `common.sh`) sits next to `test_*.sh` files in
  a skill directory
- **THEN** the runner does not execute the helper as a test

### Requirement: Test runner
`tests/run_tests.sh` SHALL be the only runner: it SHALL discover
`tests/<skill_name>/test_*.sh` and run each test as a separate subprocess. It
SHALL run every test when invoked without arguments, the tests of a single named
skill when a skill name is given, and a single named test when a test name is
given, the test name accepted with or without the `test_` prefix and the `.sh`
suffix. It SHALL exit non-zero if any test fails, and SHALL support a help
command (`-h`/`--help`) that prints a usage message and exits successfully. One
runner SHALL serve every skill, so that adding a skill's tests requires no
runner of its own.

#### Scenario: Run every test
- **WHEN** `tests/run_tests.sh` is invoked without arguments
- **THEN** every `tests/<skill_name>/test_*.sh` is executed as a separate
  subprocess

#### Scenario: Run one skill
- **WHEN** `tests/run_tests.sh` is invoked with the argument
  `docs-mcp-server-crates`
- **THEN** only that skill's tests are executed

#### Scenario: Run one test
- **WHEN** `tests/run_tests.sh` is invoked with the argument `verbosity`
- **THEN** only `test_verbosity.sh` is executed

#### Scenario: Failure propagates
- **WHEN** any executed test fails
- **THEN** the runner exits non-zero

### Requirement: Suite dependencies
A suite's helper library SHALL check the dependencies the suite needs, so that a
missing dependency is named once instead of surfacing as a failure in every
assertion that touches it. The runner SHALL stay free of any one suite's
dependencies.

#### Scenario: A missing dependency is named
- **WHEN** a dependency a suite needs is absent from `PATH`
- **THEN** the suite's helper library reports it and the test exits non-zero

### Requirement: Test isolation
Every test SHALL run the script under test inside a temporary workspace created
with `mktemp`, SHALL remove the workspace on exit through a trap, and SHALL
never touch the repository's own `target/` directory or the real
`docs-mcp-server` document store.

#### Scenario: Workspace is temporary and cleaned up
- **WHEN** a test runs and completes, whether it passes or fails
- **THEN** its workspace lives under a `mktemp` directory and is removed on
  exit

#### Scenario: The real store is unreachable
- **WHEN** a test runs the script under test
- **THEN** the `docs-mcp-server` executable resolved through PATH is the mock,
  proven by the presence of the mock's invocation log

### Requirement: Mock mechanism
The external commands of the script under test SHALL be replaced by mock
executables through a PATH prepend. Every mock SHALL log each of its
invocations — its arguments and the relevant environment variables — to a
per-test log location, and SHALL take its behavior from environment variables
set by the test. Mocks SHALL remain minimal: they record invocations and replay
configured outcomes; they SHALL NOT reimplement the real tools.

#### Scenario: Invocation logging
- **WHEN** the script under test calls a mocked command
- **THEN** the mock appends a log line carrying the command's arguments and the
  relevant environment variables

#### Scenario: Configured outcome
- **WHEN** a test configures a mock's behavior through its environment
  variables
- **THEN** the mock replays exactly that behavior for the matching invocation