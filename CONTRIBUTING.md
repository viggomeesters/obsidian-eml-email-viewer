# Contributing

Keep changes aligned with the v0.1 security model:

- no mailbox sync
- no IMAP or SMTP
- no sending, reply, forward, archive, or import workflow
- no remote content loading
- no attachment opening
- no clipboard access
- no `.eml` write-back

Run before submitting changes:

```bash
npm ci
./scripts/check.sh
```

`./scripts/check.sh` is the one local check: manifest and version rules, a clean `npm ci`, build, tests, Obsidian lint, bundle and privacy scans, and the type check. It needs Node with npm and `jq`, and checks the working tree, so commit or stash first. Enable the pre-push hook once per clone:

```bash
git config core.hooksPath .githooks
```

After publishing a release, `./scripts/check.sh --release` (needs `gh`) verifies it: tag without `v`, not a draft, the assets and the manifest version.
