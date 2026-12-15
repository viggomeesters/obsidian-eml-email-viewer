#!/bin/sh
# Local release, for as long as GitHub Actions is unavailable on this account.
# Works from a clean clone of origin/main: check the version, run
# scripts/check.sh (which installs and builds), tag, publish main.js,
# manifest.json, styles.css and SHA256SUMS.txt, and read the release back.
# The assets are the ones built in that clean clone, whether or not main.js
# is tracked in git.
#
#   ./scripts/release-local.sh 0.1.0 --dry-run   # everything except tag and publish
#   ./scripts/release-local.sh 0.1.0
#
# Only the maintainer, or an agent the maintainer asked to release.
# If publishing fails after the tag was pushed, the tag and any draft are removed
# again, so the same command can simply be run again.
set -eu

name=obsidian-eml-email-viewer
assets="main.js manifest.json styles.css"

fail() { printf 'release-local: %s\n' "$1" >&2; exit 1; }
usage="usage: scripts/release-local.sh <version> [--dry-run]"
dry=0
case $# in
1) ;;
2) [ "$2" = "--dry-run" ] || fail "$usage"; dry=1 ;;
*) fail "$usage" ;;
esac
version=$1
printf '%s' "$version" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' || fail "version must look like 1.2.3 (no v)"
for tool in gh jq git; do command -v "$tool" >/dev/null || fail "$tool is required"; done

sha256() {
	if command -v sha256sum >/dev/null; then sha256sum "$@"; else shasum -a 256 "$@"; fi
}

root=$(git rev-parse --show-toplevel)
cd "$root"
repo=$(gh repo view --json nameWithOwner -q .nameWithOwner)
url="https://github.com/$repo.git"

rc=0
git ls-remote --exit-code --tags "$url" "refs/tags/$version" >/dev/null 2>&1 || rc=$?
case $rc in
0) fail "tag $version already exists" ;;
2) ;;
*) fail "could not read the tags of $repo (git exit $rc)" ;;
esac
gh release view "$version" --repo "$repo" >/dev/null 2>&1 && fail "a release $version already exists (possibly a draft)"

cache="${XDG_CACHE_HOME:-$HOME/.cache}/$name/release"
mkdir -p "$cache"
cache=$(cd "$cache" && pwd)
work=$(mktemp -d "$cache/run.XXXXXX")
dir="$work/repo"
tagged=0
published=0
cleanup() {
	if [ $tagged -eq 1 ] && [ $published -eq 0 ]; then
		printf 'release-local: publishing failed; removing tag %s and any draft\n' "$version" >&2
		gh release delete "$version" --repo "$repo" --yes >/dev/null 2>&1 || true
		git -C "$dir" push -q origin ":refs/tags/$version" ||
			printf 'release-local: could not remove the tag; run: git push origin :refs/tags/%s\n' "$version" >&2
	fi
	cd /
	rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 130' INT TERM

printf '== Clean clone of %s main\n' "$repo"
git clone -q --branch main "$url" "$dir"
cd "$dir"
sha=$(git rev-parse HEAD)

[ -f manifest.json ] || fail "main has no manifest.json"
manifest=$(jq -r .version manifest.json)
[ "$manifest" = "$version" ] || fail "manifest.json on main has $manifest, not $version"
# The section for this version: its heading is "## [1.2.3] - date" or "## 1.2.3 - date".
awk -v v="$version" '
	/^## / { f = ($2 == v || $2 == "[" v "]"); next }
	/^\[[^]]*\]: / { f = 0 }
	f' CHANGELOG.md >"$work/notes.md"
grep -q '[^[:space:]]' "$work/notes.md" || fail "CHANGELOG.md has no section for $version"

printf '== Check and build\n'
./scripts/check.sh
for asset in $assets; do
	[ -s "$asset" ] || fail "$asset is missing or empty after the build"
done

printf '== Checksums\n'
# shellcheck disable=SC2086 # the asset list is split on purpose
sha256 $assets >"$work/SHA256SUMS.txt"
cat "$work/SHA256SUMS.txt"
{
	printf '\n---\nBuilt from %s with `scripts/release-local.sh` on a clean clone (GitHub Actions unavailable). SHA-256:\n\n```text\n' "$sha"
	cat "$work/SHA256SUMS.txt"
	printf '```\n'
} >>"$work/notes.md"

if [ $dry -eq 1 ]; then
	printf 'release-local: dry run passed for %s at %s; nothing tagged or published\n' "$version" "$sha"
	exit 0
fi

printf '== Tag %s at %s\n' "$version" "$sha"
git tag -a "$version" -m "$version"
git push -q origin "refs/tags/$version"
tagged=1

printf '== Create the release\n'
# shellcheck disable=SC2086
gh release create "$version" $assets "$work/SHA256SUMS.txt" \
	--repo "$repo" --title "$version" --notes-file "$work/notes.md" --verify-tag
published=1

printf '== Read the release back\n'
mkdir "$work/download"
gh release download "$version" --repo "$repo" -D "$work/download"
(cd "$work/download" && sha256 -c SHA256SUMS.txt)
GH_REPO="$repo" ./scripts/check.sh --release
printf 'release-local: %s published from %s\n' "$version" "$sha"
