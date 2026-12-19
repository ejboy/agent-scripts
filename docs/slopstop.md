# SlopStop

SlopStop is an optional macOS utility for scanning developer workloads. The implementation and repository
tests live in `../scripts/` and `../tests/`.

Executable: `../scripts/slopstop` (from this directory), or `slopstop` when
the repository's `scripts/` directory is on `PATH`.

## Select workloads

`--filter <pattern>` matches displayed names in both sections with a
case-sensitive Bash glob. Quote the pattern to keep your shell from expanding
it against filenames. SlopStop applies its usual eligibility rules first.

```bash
slopstop --filter 'Chrome*'
slopstop --filter 'Chrome*' --stop
slopstop --filter Gradle --stop-safe
slopstop --stop 34503
```

To stop review candidates, select them with `--filter <pattern> --stop` or
`--stop <pid>` and confirm. SlopStop shows the selected candidates and asks for
one confirmation. It rechecks each review process's owner, PID, start time, and
command line, then uses SIGTERM for ordinary processes. For a recognized launch-browser job, it
rechecks the launchctl association and removes the job once. SlopStop skips
browsers managed by other launchctl jobs. Without `--filter` or a PID, `--stop`
offers to stop verified safe workloads only. Choose either `--stop` or
`--stop-safe` per invocation.

Use `--stop <pid>` to select one review candidate by PID. It cannot be
combined with `--filter` or `--stop-safe`. The same confirmation and identity
checks apply; a PID that is not an eligible review candidate is not stopped.

Reports include PIDs for review candidates. The stop suggestion preserves the
active filter when supplied.

## Safe to stop

Only when authoritative idle evidence exists:

| Target | Condition | Stop |
|---|---|---|
| Colima | VM up (`status` is `Running` or omitted — some Colima builds omit it when healthy), zero containers on its own runtime, no k8s/k3s | `colima stop` |
| Gradle | `gradle --status` shows only IDLE daemons | `gradle --stop` |
| mvnd | `mvnd --status` shows only IDLE daemons | `mvnd --stop` |

Use `--stop` (confirm once) or `--stop-safe`. Both accept a name filter and
revalidate safe workloads immediately before using their lifecycle commands.

Kotlin daemons stay **Needs review** unless covered by Gradle status.

## Needs review

Review candidates require explicit selection by `--filter` or `--stop <pid>` and confirmation to stop through SlopStop.

- **`python -m http.server`** — matches Python running the `http.server` module; age ≥8h only (no CPU/RSS gate). Detail includes the port (default 8000). Never safe-to-stop.
- **Lima host agents** — `limactl hostagent` processes use the same review thresholds as Docker Desktop and OrbStack. Inspect instances with `limactl list`; never auto-stopped.
- Allowlisted workloads (Codex, Claude, OpenCode, other dev servers, JVM daemons not proven idle, …) with **age/CPU/RSS** gates (see thresholds below)
- **Detached debug browsers** — main Chrome/Chromium/Edge/Brave binary with headless and/or remote-debugging flags; **no** age/CPU/RSS gate; helpers and interactive sessions ignored. When SlopStop can associate the browser with a PVR Labs launch-browser job, it prints `kill: launchctl remove <label>`.
- **Browser automation** lists Playwright CLI session daemons and Chrome DevTools MCP servers at any age or resource usage, including when their Chrome instance is closed. Node invocations are recognized when the package entrypoint immediately follows the Node executable. SlopStop also recognizes the `chrome-devtools-mcp` process title.
- **Docker Desktop / OrbStack** — main app binary only (not backends/helpers); same review thresholds as Lima. These are resource-based review hints, without a container-idleness check.

### Resource gates (ps heuristic)

| Scope                | Age |     Metric |
| -------------------- | --: | ---------: |
| `python -m http.server` | ≥8h | (none) |
| Lima host agent, Docker Desktop, OrbStack | ≥8h | CPU ≥5% or RSS ≥512 MiB |
| Lima host agent, Docker Desktop, OrbStack | ≥1h | CPU ≥20% |
| Allowlisted workload | ≥8h |    CPU ≥5% |
| Allowlisted workload | ≥1h |   CPU ≥20% |
| Allowlisted workload | ≥8h | RSS ≥100 MiB |
| Otherwise-unrecognized current-user process | ≥8h | CPU ≥20% |
| Otherwise-unrecognized current-user process | ≥8h | RSS ≥1 GiB |

The thresholds are hardcoded. The RSS shown for these runtimes belongs to the
reported host agent or main app process; it is not the runtime or VM's total
memory footprint. The memory rule does not require CPU activity;
age alone does not establish that a process is abandoned. Codex and Claude
recognition covers native executables and canonical Node/Bun invocations with
the package entrypoint immediately after the runtime executable. Runtime options
before the entrypoint are not recognized by this matcher. OpenCode recognition
covers the `opencode` executable and `bun run opencode`.

Memory matches are labeled `old developer process ≥100 MiB` for recognized workloads
and `old high-memory process` for the generic fallback.

The generic CPU/memory fallback is review-only. It excludes obvious macOS
system services and never makes a process eligible for automatic stopping.

Recognized agent review rows show a Terminal.app label when their TTY matches
any tab, including background tabs. Labels use the tab's custom title when set,
otherwise a neutral `Terminal.app · /dev/ttys…` label. Window names are not used.
If enumerating all tabs fails, the lookup falls back to selected-tab TTYs.
Title lookup failures preserve these mappings. Custom titles require an unchanged
TTY layout after title collection; changes or confirmation failures use neutral labels. The lookup has an approximately two-second
budget; failures and timeouts omit labels. Detached agents do not trigger a lookup.

### Not listed

- **Raw qemu / Virtualization.framework host processes** — deliberately excluded. Host CPU is not an authoritative guest-idle signal, and killing them is not a product-level safe stop. Prefer Colima (or similar) for VM lifecycle.
- Docker/OrbStack helper and backend processes (only the main app binary is considered)
- Interactive browsers without detached-debug flags
- System processes and other users’ processes

## Validation

```bash
../tests/test-slopstop.sh
shellcheck --severity=warning ../scripts/slopstop ../tests/test-slopstop.sh
```
