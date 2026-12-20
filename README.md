# agent-scripts

[![Version](https://img.shields.io/badge/version-0.4.0-blue)](https://github.com/ejboy/agent-scripts/tree/v0.4.0)
[![skills.sh](https://skills.sh/b/ejboy/agent-scripts)](https://skills.sh/ejboy/agent-scripts)

Local-first tools for coding agents. Find related repositories by name with [RepoLink](#repolink), keep build and test output compact with [Lite tools](#lite-tools), and share workflows through [Agent Skills](#agent-skills).

## Quick installation

The simplest installer keeps the complete repository under
`~/.local/share/agent-scripts` and symlinks the four core commands and the deprecated `repo-map` compatibility command into
`~/.local/bin`.

```bash
curl -fsSL https://raw.githubusercontent.com/ejboy/agent-scripts/main/install.sh | bash
```

Ensure `~/.local/bin` is on `PATH`. If needed, run this line and add it to your shell startup file.

```bash
export PATH="$HOME/.local/bin:$PATH"
```

The installer leaves shell files unchanged. See the [installation guide](docs/installation.md) for manual setup, updates, uninstalling, and project-local pinning. Install skills separately.

## RepoLink

Use stable repository names in `AGENTS.md`, documentation, and conversations so each developer can keep checkouts wherever they like. For example, register a local [CoilBase](https://github.com/PVRLabs/coilbase) checkout once with `repolink add ~/src/coilbase`. A shared instruction might read as follows.

> Before changing the persistence layer, check how the examples in `coilbase` handle transactions.

The agent can resolve the local path directly from the registry without searching the filesystem.

```bash
repolink get coilbase
```

RepoLink also discovers registered local commands. Use `repolink command mvn-lite` to check whether the Maven wrapper is available. See [targeted discovery](docs/choosing-tools.md#targeted-repository-discovery) for registry details.

## Lite tools

These wrappers summarize successful runs so routine logs take up less space in the agent’s context. They preserve the underlying exit status and save complete failure logs. For live diagnostics, put `--full` first, as in `go-lite --full test ./...`.

| Guide | Supported workflows | Example |
| --- | --- | --- |
| [mvn-lite](docs/mvn-lite.md) | Maven builds, tests, packaging, installation and verification | `mvn-lite clean verify` |
| [npm-lite](docs/npm-lite.md) | npm scripts `verify` and `test:unit`, direct `node --test` | `npm-lite run test:unit` |
| [go-lite](docs/go-lite.md) | Go tests | `go-lite test ./...` |

In [measured successful runs](docs/choosing-tools.md#measured-output-savings), the Scriptella Maven reactor went from 928 lines to one and npm Tape tests from 1,476 lines to one. Results vary by workflow. These figures measure visible output only, with no estimate of token savings or execution speed.

## Agent Skills

The **general-purpose skills** teach agents to find local repositories and commands (`repolink`) and choose compact build and test commands (`lite-tools`). Install both globally with the Skills CLI.

```bash
npx skills add ejboy/agent-scripts --global --skill repolink --skill lite-tools
```

The [specialized development skills](skills/README.md) are **experimental**. They cover [CoilBase](https://github.com/PVRLabs/coilbase) and Jdbi development ([`coilbase-development`](skills/coilbase-development/SKILL.md)), Spring Boot and JPA migrations ([`coilbase-spring-migration`](skills/coilbase-spring-migration/SKILL.md), [`coilbase-jpa-migration`](skills/coilbase-jpa-migration/SKILL.md)), and framework-native monitoring ([`lightweight-monitoring`](skills/lightweight-monitoring/SKILL.md)).

## Additional utilities

Optionally [add the full scripts directory to PATH](docs/installation.md#optional-additional-utilities) to run these by name.

Prefer Playwright CLI for new browser automation workflows. Both legacy browser tools predate agent-oriented tools such as Playwright CLI.

- **Legacy** [html-screenshot](docs/additional-utilities.md#html-screenshot) renders local HTML or a URL to PNG with headless Chrome.
- **Legacy** [launch-browser](docs/additional-utilities.md#launch-browser) manages a reusable Chrome DevTools session on macOS.
- **Specialized, maintenance mode** [vscode-test](docs/additional-utilities.md#vscode-test) launches and inspects VS Code extension test sessions on macOS.
- **Optional** [slopstop](docs/slopstop.md) scans macOS workloads read-only by default and can stop verified idle services on request.

## Project status and license

The project is experimental. Development focuses on RepoLink, Lite tools, and reusable skills. The deprecated `repo-map` command and skill remain available for compatibility. Use `repolink` in new instructions.

[MIT license](LICENSE) · [Release maintenance](maintainers/README.md)
