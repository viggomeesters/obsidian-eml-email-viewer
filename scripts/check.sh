#!/bin/sh
# The one local check for this repository: run it before every push and release.
# Shared Obsidian plugin checks first (manifest, npm ci, build, tests, lint,
# bundle and privacy scans), then the type check the build skips.
set -eu
cd "$(dirname "$0")/.."
sh scripts/check-obsidian.sh "$@"
echo "==> Type check"
npx tsc --noEmit
echo "All checks passed."
