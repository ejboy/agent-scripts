# Changelog

## Unreleased

## 0.4.1 - 2026-12-24

### Fixed

- `npm-lite` keeps workspace script headings near selected failures and the final log excerpt when it can identify them. Direct Node tests skip npm heading detection.
- `mvn-lite` lists failed reactor modules, keeps identical goal failures from different projects separate, and reserves space for compiler, test, dependency, and POM errors.
- `html-screenshot` rejects directory paths as screenshot destinations before starting Chrome.

### Added

- `slopstop --stop <pid>` selects one eligible review candidate and asks for confirmation before stopping it.

## 0.4.0 - 2026-12-17

- Refocused the project on RepoLink, Lite tools, and reusable Agent Skills, with clearer documentation and skill organization.
- Recommended the installer’s core command links in `~/.local/bin`, with the full scripts directory available optionally.
- Curated RepoLink built-ins to `repolink`, `mvn-lite`, `npm-lite`, and `go-lite`.
- Compatibility change: `html-screenshot`, `launch-browser`, and `vscode-test` are no longer registered as built-in RepoLink commands. They remain available as standalone utilities, and user registrations remain supported.

### Fixed

- Failed archive installations now clean up temporary files. If rollback fails, the installer preserves the previous installation and prints its recovery path.
- RepoLink preserves the original registry and removes the temporary file if a write or rename fails. A partial write no longer reports success or replaces the registry.
- `launch-browser --foreground --isolated` removes the temporary profile if it cannot create the Chrome log.
