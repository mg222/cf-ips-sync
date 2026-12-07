# Changelog

## 0.1.0 — unreleased
- Fetch Cloudflare ranges from the API (`SOURCE=api`) or text lists (`SOURCE=text`)
- Validation: CIDR syntax, no catch-all prefixes, minimum counts, shrink guard
- Atomic write with `.prev` backup, `CHECK_CMD` with automatic rollback, `RELOAD_CMD` only on change
- Dry-run diff, flock-based locking, healthchecks.io pings
- systemd service + timer, Makefile install, shellcheck + bats CI
