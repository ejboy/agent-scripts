# Changelog

## Unreleased

### Fixed

- Failed archive installations now clean up temporary files. If rollback fails, the installer preserves the previous installation and prints its recovery path.
- RepoLink preserves the original registry and removes the temporary file if a write or rename fails. A partial write no longer reports success or replaces the registry.
- `launch-browser --foreground --isolated` removes the temporary profile if it cannot create the Chrome log.
