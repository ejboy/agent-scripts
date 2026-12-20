# RepoLink

RepoLink answers two questions a coding agent often has when working across projects.
Where is the other checkout? Which local helpers are available to work with it?

Each developer keeps a small local registry. Shared instructions can refer to a
repository by name even when its location differs across machines. RepoLink
works offline without an AI service or a filesystem scan.

## Quick start

After [installing Agent Scripts](installation.md), suppose you're working in
a Java application built on CoilBase and want to inspect transaction examples in a separate
[CoilBase](https://github.com/PVRLabs/coilbase) checkout. Register it once on
this machine, substituting your own checkout path.

```bash
repolink add ~/src/coilbase
```

Use the name printed by `add` (here, `coilbase`) from any working directory.

```bash
repolink get coilbase
repolink show coilbase
repolink command mvn-lite
```

`get` prints just the path. `show` includes notes and any helpers registered
for CoilBase. The last command checks for [mvn-lite](mvn-lite.md), a helper
provided by Agent Scripts that you can use across Maven projects.

## Using RepoLink with coding agents

A project's `AGENTS.md` can give the agent a specific task and a fallback.

> Before changing transaction handling, use `repolink get coilbase` to locate
> the checkout and review its transaction examples. If the lookup fails, ask
> for the checkout location. If you need to build the examples, check
> `repolink command mvn-lite` and follow CoilBase's build instructions.

For a quick look at the checkout, pass the path directly to Git. Quoting keeps
paths with spaces intact, and `&&` skips Git if the lookup fails.

```bash
coilbase="$(repolink get coilbase)" && git -C "$coilbase" status --short
```

Use the project's explicit paths and commands when provided. Otherwise, look
up known names directly to keep unrelated entries out of the conversation.
Use `repolink list` or `repolink commands` when you need to discover a name.
The [RepoLink Skill](../skills/repolink/SKILL.md) gives agents this guidance.

### Natural-language discovery

With the RepoLink skill installed, you can refer to registered repositories and
tools in a coding session without remembering their paths or CLI subcommands.
For example, you can prompt your coding agent with:

- “Use RepoLink to find coilbase.”
- “RepoLink coilbase. Check how it handles transactions.”
- “Compare this implementation with the one in coilbase using RepoLink.”
- “Use RepoLink to check whether mvn-lite is available.”

These are prompts for a coding agent, not CLI syntax. The skill guides the
agent to use targeted lookups such as `repolink get NAME` for a known repository
and `repolink command NAME` for a registered command, without listing the
entire registry or searching the filesystem. See the README for
[skill installation instructions](../README.md#agent-skills).

## Command reference

| Command | Behavior |
| --- | --- |
| `repolink` or `repolink list` | List names, paths, descriptions and associated commands. Mark built-ins and missing directories. |
| `repolink add [PATH]` | Register the Git worktree containing the given directory or the current directory. Print the inferred name. |
| `repolink get NAME` | Print only the registered path. Fail if the directory is missing. |
| `repolink show NAME` | Show path, directory status, description, notes and command details. Succeeds even if the registered directory is missing. |
| `repolink remove NAME` | Delete the user registration and its command records. Leave the checkout untouched. |
| `repolink command NAME` | Show every matching registration with repository, availability, resolved path and description. |
| `repolink commands` | List registered commands, repositories and descriptions without checking availability. |
| `repolink commands --check` | Check every registered command and print a table of statuses and paths. |
| `repolink --help` | Show usage and the registry path. Use `-h` or `--help` after any subcommand for its usage. |
| `repolink --version` | Print the installed version. |

### Command availability and exit status

Registration describes a helper. Availability means Bash can find an executable
by that name on the current `PATH`. RepoLink never runs the helper or verifies
that the executable comes from the named repository. Check the reported path
if you have multiple installations.

- `repolink command NAME` exits 0 for an available registered command. It exits
  1 for an unknown name or a registered but unavailable helper. The latter
  prints `Status: missing` and `Path: -`.
- `repolink commands --check` exits 0 if all registered commands resolve and
  1 if any are missing, including custom helpers. Use a targeted check when
  only one helper matters.

Successful operations exit 0. Invalid arguments, unknown repositories,
missing paths for `get`, and registry validation errors exit 1. Errors go to
standard error. Help works even with a malformed registry.

## Built-in registrations

`repolink get agent-scripts` resolves the installation root from the script's
location, following symlinks. The name `agent-scripts` is reserved. You cannot
remove it or attach user command records to it.

RepoLink registers `repolink`, `mvn-lite`, `npm-lite` and `go-lite` when their
scripts are executable in the same scripts directory. These built-ins work
without a registry file. [Optional utilities](installation.md#optional-additional-utilities)
and the deprecated `repo-map` command have no built-in registrations, even
when they are on `PATH`.

## Customizing the local registry

`repolink add` creates `~/.agent-scripts/repo-map` as needed and stores the
physical path to the Git worktree root. It takes the name from the last part
of the `origin` URL, stripping a trailing slash and `.git` suffix, or falls
back to the root directory name. It leaves the description and notes empty.

Edit the file directly to fill in those fields or register a helper. For
example, if your team provides a `coilbase-test` executable, update the existing
CoilBase line and add a command line. Keep your own absolute path.

```text
repo|coilbase|/home/sam/src/coilbase|Persistence framework|See examples for transactions
command|coilbase|coilbase-test|Run the CoilBase integration tests
```

- `repo|name|path|description|notes` requires a unique name and a path.
  Use a literal absolute path because RepoLink does not expand `~` or `$HOME`.
- `command|repository|command|description` requires a user repository name
  and a command name. The description is optional. Multiple repositories
  can register the same command. Registration does not install it or change `PATH`.

Use one record per line. Keep pipes and newlines out of field values.
Blank lines and lines starting with `#` are ignored. Check your edits with
`repolink show coilbase` and `repolink command coilbase-test`.

You can also replace an inferred repository name with a stable alias by editing
the `repo` record. The alias must be unique and cannot be `agent-scripts`.
Update the repository field of every associated `command` record at the same
time. For example, rename `coilbase` to `coilbase-main` in both records above,
then use `repolink get coilbase-main`.

Aliases are useful for multiple checkouts with the same origin. Rename the
first registration before running `add` for the second checkout, since `add`
rejects an inferred name that is already registered. Then rename the second
registration as well, or retain its inferred name.

## Troubleshooting

- **Unknown repository.** Use the registered name, including any alias you
  assigned. RepoLink
  suggests case-insensitive partial matches on standard error.
- **Already registered.** Inspect the existing entry with `show`. Two
  checkouts with the same origin can produce the same name.
- **Missing checkout.** If the checkout moved, edit its path in place to
  preserve notes and commands. Use `remove` if you no longer need the entry.
  After registration, RepoLink checks only whether the directory exists.
- **Unknown command.** Check `repolink commands` for the registration.
  If the command is listed but marked missing by `--check`, check the
  agent's `PATH` and executable permissions.
- **Registry errors.** Check the record delimiters, duplicate or reserved
  repository names, and command records referring to absent repositories.

## Compatibility

The deprecated [repo-map command](../scripts/repo-map) forwards to `repolink`.
The registry path is unchanged. Existing registrations need no migration.
Use `repolink` in new instructions.
