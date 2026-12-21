# project-libraries-listing Specification

## Purpose

Defines the markdown listing of the project's third-party libraries: what
`project-libraries/list-libraries.sh` prints for an agent choosing which library
to query, how the libraries TOML's `description` field maps into that document,
and the coverage the skill's test suite must provide for it.

## Requirements

### Requirement: Markdown listing on stdout
`list-libraries.sh` SHALL print a markdown document describing the project's
libraries to stdout. It SHALL write no file: the document exists only as the
script's output, so that no generated artifact can go stale against the TOML it
was rendered from.

#### Scenario: The document is printed, not saved
- **WHEN** the script is run in a directory holding a libraries TOML
- **THEN** the document is printed to stdout and no new file appears in that
  directory

#### Scenario: The document is capturable
- **WHEN** the script's stdout is redirected to a file
- **THEN** that file holds exactly the printed document

### Requirement: Document shape
The document SHALL open with a single `# ` title line, followed by
one `## <name>` section per listed library whose body is that library's
`description`. Sections SHALL be separated by a blank line, and the title
SHALL be printed by the script itself rather than carried in the TOML. An
inventory holding no listed library SHALL be stated explicitly rather than
left as a bare title.

#### Scenario: Two described libraries
- **WHEN** the TOML lists `dasel` and `jq`, each with a one-line description
- **THEN** the output is the title line, then a `## dasel` section carrying its
  description, then a `## jq` section carrying its description

#### Scenario: An empty inventory
- **WHEN** the TOML declares no `[[libraries]]` table
- **THEN** the output is the title line followed by a line reading
  `No libraries available`, and the script exits successfully

### Requirement: Multiline descriptions are preserved
A `description` written as a TOML multiline string SHALL appear in the document
with its internal newlines intact, so that a description spanning several lines
stays readable as several lines. Whitespace at either end of the value SHALL NOT
produce blank lines around the section.

#### Scenario: A multiline description
- **WHEN** an entry's description is a multiline basic string spanning three
  lines
- **THEN** those three lines appear under the entry's heading, on separate lines

#### Scenario: The trailing newline of a multiline string
- **WHEN** a multiline description ends with a newline before its closing
  delimiter
- **THEN** no blank line is emitted between that section and the next heading

### Requirement: A missing description yields a bare heading
An entry that declares no `description` SHALL still appear, as its `## <name>`
heading with no body. The heading SHALL NOT be followed by blank lines standing
in for the absent body.

#### Scenario: An entry without a description
- **WHEN** an entry carries `name` and `url` but no `description`
- **THEN** the output carries that entry's heading alone, with the next heading
  following it without intervening blank lines

### Requirement: Nameless entries are skipped
An entry without a `name` SHALL be omitted from the document: the name is the
only key an agent can act on, since it is the name a library is queried under.

#### Scenario: An entry with a description but no name
- **WHEN** the TOML holds an entry carrying a `description` and a `url` but no
  `name`
- **THEN** that entry contributes no section to the document

### Requirement: Machine fields and guidance are excluded
The document SHALL NOT carry a library's `url`, its `scrape-args`, or any
instruction about how to query `docs_mcp_server`. Those serve the indexing
script or the skill's own instructions; repeating them here would create a
second copy free to drift from the first.

#### Scenario: Scrape configuration is absent
- **WHEN** the TOML entries carry `url` and `scrape-args`
- **THEN** neither value appears anywhere in the document

#### Scenario: No duplicated guidance
- **WHEN** the document is printed
- **THEN** it contains no explanation of how to search the document store

### Requirement: Input selection
The script SHALL read the libraries TOML from the path given as its first
positional argument, defaulting to `docs-mcp-server-libraries.toml` in the
current directory.

#### Scenario: Default path
- **WHEN** the script is run with no argument in a directory holding
  `docs-mcp-server-libraries.toml`
- **THEN** that file is the one rendered

#### Scenario: Explicit path
- **WHEN** the script is run with a path argument
- **THEN** the file at that path is the one rendered

### Requirement: Unusable input fails loudly
When the TOML file does not exist, or cannot be parsed, the script SHALL print
an error to stderr and exit non-zero. A partial document SHALL NOT be printed
for input the script could not read.

#### Scenario: Missing file
- **WHEN** the script is run with a path that does not exist
- **THEN** it prints an error naming that path to stderr and exits non-zero

#### Scenario: Malformed TOML
- **WHEN** the file at the given path is not valid TOML
- **THEN** the script exits non-zero and prints no document

### Requirement: Help command
The script SHALL support `-h` and `--help`, printing a usage message and exiting
successfully, and SHALL handle them before any other argument parsing.

#### Scenario: Help is printed
- **WHEN** the script is run with `--help`
- **THEN** it prints a usage message and exits successfully

### Requirement: dasel is the only added dependency
Among executables that are not preinstalled on most Linux/macOS systems, the
script SHALL require `dasel` alone, and its header requirements comment SHALL
list it in the prescribed two-part section. In particular `jq` SHALL NOT be
required: the TOML input already makes dasel mandatory, and a second parser
would add a dependency for no gain.

#### Scenario: The document is produced without jq
- **WHEN** the script runs with `jq` absent from `PATH`
- **THEN** it still prints the complete document

### Requirement: The skill points at the script
`project-libraries/SKILL.md` SHALL direct the agent to obtain the listing by
running `list-libraries.sh` and reading its output, rather than by reading the
TOML file, and SHALL describe `description` as a field of a library entry.

#### Scenario: The documented procedure
- **WHEN** an agent reads `project-libraries/SKILL.md` to find a library's
  documentation
- **THEN** the procedure it is given is to run the script, and the entry fields
  it is told about include `description`

### Requirement: Suite coverage
The `project-libraries` test suite SHALL cover the listing script's multiline
descriptions, a missing `description`, an entry without a `name`, the absence of
`url` and `scrape-args` from the document, the empty inventory, and the help
command. The suite's helper library SHALL allow a test to name which script of
the skill is under test, since the suite now covers two.

#### Scenario: Multiline coverage
- **WHEN** the suite runs
- **THEN** a test asserts that a multiline description's lines survive into the
  document and that no blank line precedes the following heading

#### Scenario: A second script is testable
- **WHEN** a test targets `list-libraries.sh`
- **THEN** it runs that script rather than `update-libraries.sh`, inside the
  same isolated temporary workspace