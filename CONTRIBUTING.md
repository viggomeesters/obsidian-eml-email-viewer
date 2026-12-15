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

## Releasing

Only the maintainer releases, after the version bump and the changelog section are merged to `main`. The script works from a clean clone of `main`, runs `./scripts/check.sh` as its gate, tags, publishes `main.js`, `manifest.json`, `styles.css` and `SHA256SUMS.txt`, and reads the release back with `./scripts/check.sh --release`.

- Dry run (everything except the tag and the release): `./scripts/release-local.sh <version> --dry-run`
- Release: `./scripts/release-local.sh <version>`
- The release workflow in `.github/workflows` is not used while GitHub Actions is unavailable.

A published release is never replaced; a fix gets a new version.
