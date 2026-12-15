#!/bin/sh
# check-obsidian.sh v9 — shared Obsidian plugin check from the obsidian-plugin skill.
# Copy to scripts/check-obsidian.sh in a plugin repository and call it from
# scripts/check.sh (the repository's single check entry). Update by copying a
# newer version over it; the version on the first line tells which one you have.
#
# Usage: scripts/check-obsidian.sh [--dir PLUGIN_DIR] [--release]
#   --dir DIR   folder with the plugin's package.json and manifest.json
#               (default: the repository root, else plugin/)
#   --release   after publishing: also check the GitHub release for the manifest version
#
# Every FAIL is a reason the community review or a user install has rejected a
# plugin before; WARN lines are printed but do not fail.
set -eu

cd "$(dirname "$0")/.."
# Git exports GIT_DIR and friends to hooks; clear them so nothing below writes
# into this repository by accident.
unset $(git rev-parse --local-env-vars)

dir=""
release=0
while [ $# -gt 0 ]; do
	case "$1" in
		--dir) [ $# -ge 2 ] || { echo "--dir needs a value" >&2; exit 2; }; dir="$2"; shift 2 ;;
		--release) release=1; shift ;;
		*) echo "unknown argument: $1" >&2; exit 2 ;;
	esac
done

warnings=0
step() { printf '\n==> %s\n' "$1"; }
fail() { printf 'FAIL: %s\n' "$1" >&2; exit 1; }
warn() { printf 'WARN: %s\n' "$1" >&2; warnings=$((warnings + 1)); }

# Development-machine guard. A machine whose owner does plugin work on one host
# only names that host in ~/.config/obsidian-plugin/dev-host (under
# XDG_CONFIG_HOME when set); everywhere else the check (and so the pre-push
# hook) stops. Without the file nothing changes. Names compare without case and
# without a domain part, so "Host.local" and "host" are the same machine.
devhost_file="${XDG_CONFIG_HOME:-$HOME/.config}/obsidian-plugin/dev-host"
if [ -f "$devhost_file" ]; then
	short() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | sed 's/\..*//'; }
	devhost=$(sed -n '/[^[:space:]]/{p;q;}' "$devhost_file" | tr -d '[:space:]') || fail "cannot read $devhost_file"
	[ -n "$devhost" ] || fail "$devhost_file is empty; write the development host's name in it"
	here=$(uname -n) || fail "cannot read this machine's host name (uname -n)"
	if [ "$(short "$here")" != "$(short "$devhost")" ]; then
		fail "plugin work belongs on '$devhost', not on '$here' ($devhost_file); run it there"
	fi
fi

command -v jq >/dev/null || fail "jq is required"
command -v npm >/dev/null || fail "npm is required"
command -v node >/dev/null || fail "node is required"

if [ -z "$dir" ]; then
	if [ -f package.json ] && [ -f manifest.json ]; then dir=.
	elif [ -f plugin/package.json ] && [ -f plugin/manifest.json ]; then dir=plugin
	else fail "no plugin folder found; pass --dir"
	fi
fi
[ -f "$dir/manifest.json" ] || fail "$dir/manifest.json missing"

step "Repository root files"
# Obsidian reads manifest.json and versions.json from the root of the default branch.
for f in manifest.json versions.json README.md; do
	[ -f "$f" ] || fail "$f missing in the repository root"
done
ls LICENSE* >/dev/null 2>&1 || fail "no LICENSE file in the repository root"
if [ "$dir" != . ]; then
	cmp -s manifest.json "$dir/manifest.json" || fail "manifest.json differs from $dir/manifest.json"
fi

step "Manifest"
m=manifest.json
id=$(jq -r '.id // ""' "$m")
name=$(jq -r '.name // ""' "$m")
version=$(jq -r '.version // ""' "$m")
min=$(jq -r '.minAppVersion // ""' "$m")
desc=$(jq -r '.description // ""' "$m")
for field in id name version minAppVersion description author isDesktopOnly; do
	jq -e "has(\"$field\")" "$m" >/dev/null || fail "manifest.json has no $field"
done
printf '%s' "$id" | grep -Eq '^[a-z0-9_-]+$' || fail "id '$id' must be lowercase letters, digits and dashes"
case "$id" in *_*) warn "id '$id' has an underscore; dashes are the convention" ;; esac
case "$id" in *obsidian*) fail "id '$id' must not contain 'obsidian'" ;; esac
case "$id" in *plugin) fail "id '$id' must not end with 'plugin'" ;; esac
printf '%s' "$name" | grep -iq obsidian && fail "name '$name' must not contain 'Obsidian'"
case "$name" in *[Pp]lugin) warn "name '$name' ends with 'Plugin'; the review asks for a plain name" ;; esac
printf '%s' "$version" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' || fail "version '$version' must be x.y.z"
printf '%s' "$min" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' || fail "minAppVersion '$min' must be x.y.z"
printf '%s' "$desc" | grep -iq obsidian && fail "description must not mention Obsidian"
printf '%s' "$desc" | grep -Eiq '^this (is a )?plugin' && fail "description must not start with 'This plugin'"
len=$(jq -r '.description | length' "$m")
[ "$len" -le 250 ] || fail "description is $len characters; keep it at most 250"
case "$desc" in *. | *\? | *! | *\)) ;; *) fail "description must end with . ? ! or )" ;; esac

step "Versions"
pkg="$dir/package.json"
[ "$(jq -r .version "$pkg")" = "$version" ] || fail "$pkg version differs from manifest $version"
[ "$(jq -r --arg v "$version" '.[$v] // ""' versions.json)" = "$min" ] ||
	fail "versions.json must map $version to minAppVersion $min"

step "Dependencies (npm ci, no legacy peer deps)"
for rc in .npmrc "$dir/.npmrc"; do
	if [ -f "$rc" ] && grep -Eq '^[[:space:]]*legacy-peer-deps[[:space:]]*=[[:space:]]*true' "$rc"; then
		fail "$rc sets legacy-peer-deps; the review installs without it"
	fi
done
jq -e '.devDependencies["eslint-plugin-obsidianmd"] // .dependencies["eslint-plugin-obsidianmd"]' "$pkg" >/dev/null ||
	fail "$pkg lacks eslint-plugin-obsidianmd (the official linter the review runs)"
[ -f "$dir/package-lock.json" ] || fail "$dir/package-lock.json missing; this check installs with npm ci"
jq -e '.scripts.build' "$pkg" >/dev/null || fail "$pkg has no build script"
jq -e '.scripts.lint' "$pkg" >/dev/null || fail "$pkg has no lint script"
(cd "$dir" && npm ci --no-audit --no-fund)

step "Build"
(cd "$dir" && npm run build)
[ -f "$dir/main.js" ] || fail "build produced no $dir/main.js"
if git ls-files --error-unmatch "$dir/main.js" >/dev/null 2>&1; then
	git diff --quiet -- "$dir/main.js" || fail "committed $dir/main.js is out of date; run npm run build and commit it"
fi

if jq -e '.scripts.test' "$pkg" >/dev/null; then
	step "Tests"
	(cd "$dir" && npm test)
else
	warn "$pkg has no test script"
fi

step "Lint (eslint-plugin-obsidianmd)"
# The community review lists lint warnings too (for example a settings tab
# without getSettingDefinitions or a deprecated API), so a warning fails here.
(cd "$dir" && npm run lint -- --max-warnings 0) || fail "lint errors or warnings; the community review shows warnings as well"

step "Bundle"
hits=$(grep -nE '(^|[^A-Za-z0-9_$.])eval\(|new Function\(' "$dir/main.js" | cut -c1-160 || true)
[ -z "$hits" ] || { printf '%s\n' "$hits"; fail "$dir/main.js contains eval( or new Function(; the review rejects dynamic code"; }
# A lookbehind in a regex literal is a syntax error on iOS before 16.4 and stops the
# whole plugin from loading; one built with new RegExp inside try/catch can fall back.
set +e
node -e '
const s = require("fs").readFileSync(process.argv[1], "utf8");
const re = /\(\?<[=!]/g;
let m, literal = 0, built = 0;
while ((m = re.exec(s))) {
	const before = s.slice(Math.max(0, m.index - 200), m.index);
	if (/RegExp\(\s*["\x27`][^"\x27`]*$/.test(before)) { built++; continue; }
	literal++;
	console.log("  " + s.slice(Math.max(0, m.index - 60), m.index + 30).replace(/\s+/g, " "));
}
process.exit(literal ? 1 : built ? 2 : 0);
' "$dir/main.js"
status=$?
set -e
case $status in
	0) ;;
	1) fail "$dir/main.js has a lookbehind regex literal; it breaks the plugin on iOS before 16.4" ;;
	2) warn "$dir/main.js builds a lookbehind with new RegExp; keep it in try/catch with a fallback" ;;
	*) fail "lookbehind scan failed (status $status)" ;;
esac
# The review's CSS lint warns on :has, which invalidates selectors broadly.
if [ -f "$dir/styles.css" ] && grep -n ':has(' "$dir/styles.css"; then
	fail "styles.css uses :has; the review's CSS lint warns on it (set a class from code instead)"
fi
if [ -f "$dir/styles.css" ] && grep -n '!important' "$dir/styles.css"; then
	warn "styles.css uses !important; themes and users cannot override it"
fi
# Fixed colours ignore the theme and light/dark; Obsidian's variables follow both.
if [ -f "$dir/styles.css" ]; then
	colours=$(node -e '
const css = require("fs").readFileSync(process.argv[1], "utf8").replace(/\/\*[\s\S]*?\*\//g, "");
const re = /([\w-]+)\s*:\s*([^;{}]+)[;}]/g;
let m, n = 0;
while ((m = re.exec(css))) {
	const value = m[2].replace(/var\(\s*--[\w-]+\s*,[^()]*\)/g, "var()");
	if (!/#[0-9a-fA-F]{3,8}\b|\b(rgb|hsl)a?\(\s*[0-9.]/.test(value)) continue;
	if (n++ < 3) console.log("  " + m[1] + ": " + m[2].trim().replace(/\s+/g, " ").slice(0, 70));
}
console.log(n);
' "$dir/styles.css")
	count=$(printf '%s\n' "$colours" | tail -n 1)
	if [ "$count" -gt 0 ]; then
		printf '%s\n' "$colours" | sed '$d'
		warn "styles.css sets $count fixed colour(s); use Obsidian's variables (--text-*, --background-*, --color-red and friends, --code-* for syntax) so themes and light/dark apply"
	fi
fi
# The build under check is the release build: minified, no sourcemap.
grep -q 'sourceMappingURL=' "$dir/main.js" && warn "$dir/main.js carries a sourcemap; npm run build must be the production build"
lines=$(wc -l <"$dir/main.js" | tr -d ' ')
[ $(( $(wc -c <"$dir/main.js") / (lines + 1) )) -ge 150 ] || warn "$dir/main.js is not minified; set minify for the production build"

step "Footprint"
# Light by default: Obsidian API, plain DOM and CSS. A UI framework fails, a
# shell-out needs isDesktopOnly, and the size line belongs in the report.
fw=$(jq -r '((.dependencies // {}) + (.devDependencies // {})) | keys[]' "$pkg" |
	grep -E '^(react|react-dom|preact|vue|svelte|solid-js|lit|lit-html|jquery|alpinejs|mithril|@angular/core|tailwindcss|bootstrap)$' | tr '\n' ' ' | sed 's/ $//' || true)
[ -z "$fw" ] || fail "$pkg lists a UI framework or CSS toolkit ($fw); build the UI with the Obsidian API, plain DOM and CSS"
if grep -q 'child_process' "$dir/main.js" && [ "$(jq -r .isDesktopOnly "$m")" != true ]; then
	fail "$dir/main.js uses child_process but isDesktopOnly is not true; mobile has no Node"
fi
# Packages the source imports that Obsidian does not provide end up inside main.js,
# whether package.json lists them under dependencies or devDependencies.
srcfiles=$(git -c core.quotePath=false ls-files -- "$dir" | grep -E '(^|/)(src/.*\.(ts|tsx|js|jsx|mjs)|main\.tsx?)$' |
	grep -vE '\.d\.ts$|\.(test|spec)\.|(^|/)(tests?|__tests__)/' || true)
# The review's lint accepts requireApiVersion only with a string literal; a guard
# written with a constant is not seen, and the guarded call then fails the review as
# "Uses Obsidian APIs newer than the declared minAppVersion". The local lint
# (eslint-plugin-obsidianmd 0.5 and later) resolves the constant and stays green.
guards=$(printf '%s\n' "$srcfiles" | node -e '
const fs = require("fs");
for (const f of fs.readFileSync(0, "utf8").split("\n").filter(Boolean)) {
	let s;
	try { s = fs.readFileSync(f, "utf8"); } catch { continue; }
	// Comments are blanked, keeping line breaks so the line numbers stay right.
	s = s.replace(/\/\*[\s\S]*?\*\//g, (c) => c.replace(/[^\n]/g, " ")).replace(/^[ \t]*\/\/.*$/gm, "");
	const re = /\brequireApiVersion\s*\(\s*[^\s"\x27]/g;
	let m;
	while ((m = re.exec(s))) {
		const line = s.slice(0, m.index).split("\n").length;
		console.log("  " + f + ":" + line + ": " + s.split("\n")[line - 1].trim().slice(0, 100));
	}
}
')
[ -z "$guards" ] || { printf '%s\n' "$guards"; fail "requireApiVersion is called with something other than a string literal; the review only recognises requireApiVersion(\"1.13.0\") as a guard"; }
bundled=$(printf '%s\n' "$srcfiles" | node -e '
const fs = require("fs");
const builtin = new Set(require("module").builtinModules);
const found = new Set();
for (const f of fs.readFileSync(0, "utf8").split("\n").filter(Boolean)) {
	// Left out of the scan: whole-line comments, and type-only imports and
	// re-exports (erased at build time), matched as one statement so code
	// without semicolons does not lose the import that follows.
	let s;
	try { s = fs.readFileSync(f, "utf8"); } catch { continue; }
	s = s.replace(/^[ \t]*(\/\/|\/\*|\*).*$/gm, "")
		.replace(/\b(?:import|export)\s+type\s+(?:[\w$]+\s*,?\s*)?(?:\{[^}]*\}|\*(?:\s*as\s+[\w$]+)?)?\s*from\s*["\x27][^"\x27]+["\x27]/g, "");
	const re = /(?:\bfrom\s*|\bimport\s*\(?\s*|\brequire\s*\(\s*)["\x27]([@A-Za-z0-9][A-Za-z0-9@._\/:-]*)["\x27]/g;
	let m;
	while ((m = re.exec(s))) {
		const spec = m[1];
		if (/^[./]/.test(spec) || spec.startsWith("node:") || spec.startsWith("@/")) continue;
		const name = spec.split("/").slice(0, spec.startsWith("@") ? 2 : 1).join("/");
		if (builtin.has(name) || /^(obsidian|electron|@codemirror\/.*|@lezer\/.*)$/.test(name)) continue;
		found.add(name);
	}
}
process.stdout.write([...found].sort().join(", "));
')
size=$(wc -c <"$dir/main.js" | tr -d ' ')
line="main.js $(awk -v b="$size" 'BEGIN { printf "%.1f kB", b / 1000 }')"
[ -f "$dir/styles.css" ] && line="$line, styles.css $(wc -c <"$dir/styles.css" | awk '{ printf "%.1f kB", $1 / 1000 }')"
printf 'Footprint: %s; bundled packages: %s\n' "$line" "${bundled:-none}"
grep -q 'AGFzbQ' "$dir/main.js" && warn "$dir/main.js carries inlined WebAssembly; name what needs it in the report"
# Does a bundled package repeat what Obsidian or the browser already ships? A
# warning, not a failure: the function decides, but the report says why the
# built-in is not enough.
for p in $(printf '%s' "$bundled" | tr -d ','); do
	have=""
	case "$p" in
		yaml | js-yaml | yamljs) have="parseYaml/stringifyYaml" ;;
		gray-matter | front-matter) have="getFrontMatterInfo, parseYaml and fileManager.processFrontMatter" ;;
		moment | dayjs | date-fns | luxon) have="moment (import it from obsidian) and Intl" ;;
		axios | node-fetch | got | ky | superagent | cross-fetch) have="requestUrl" ;;
		lodash | lodash-es | lodash.* | underscore | debounce | throttle-debounce) have="debounce and plain JavaScript" ;;
		lucide | lucide-static | feather-icons | @fortawesome/* | @tabler/icons*) have="setIcon with the built-in Lucide icons (addIcon for one of your own)" ;;
		marked | markdown-it | showdown | remark | micromark) have="MarkdownRenderer.render" ;;
		turndown) have="htmlToMarkdown" ;;
		dompurify | sanitize-html | xss) have="sanitizeHTMLToDom" ;;
		fuse.js | fuzzysort | fuzzy | minisearch) have="prepareFuzzySearch/prepareSimpleSearch" ;;
		highlight.js | prismjs | shiki) have="loadPrism" ;;
		mermaid) have="loadMermaid" ;;
		pdfjs-dist) have="loadPdfJs" ;;
		katex | mathjax | mathjax-full) have="loadMathJax/renderMath" ;;
		@xmldom/xmldom | xmldom | fast-xml-parser | xml2js | jsdom | cheerio | node-html-parser | htmlparser2) have="DOMParser" ;;
		uuid | nanoid | crypto-js | js-sha256 | md5) have="crypto.randomUUID and crypto.subtle" ;;
		buffer | base64-js | js-base64) have="arrayBufferToBase64/base64ToArrayBuffer, TextEncoder/TextDecoder" ;;
		path-browserify | upath) have="normalizePath" ;;
		classnames | clsx) have="toggleClass/addClass" ;;
		tippy.js | @popperjs/core | @floating-ui/*) have="setTooltip, Menu and HoverPopover" ;;
		pako | zlib | browserify-zlib) have="DecompressionStream/CompressionStream" ;;
	esac
	[ -z "$have" ] || warn "bundles $p while Obsidian or the browser already has $have; drop it or say in the report why that is not enough"
done

step "Cleanup on unload"
# A timer or a listener on the window or document outlives the plugin unless
# Obsidian owns it (registerInterval, registerDomEvent) or the code removes it.
leaks=$(printf '%s\n' "$srcfiles" | node -e '
const fs = require("fs");
for (const f of fs.readFileSync(0, "utf8").split("\n").filter(Boolean)) {
	const s = fs.readFileSync(f, "utf8");
	const at = (i) => f + ":" + s.slice(0, i).split("\n").length;
	let m;
	const timer = /\bsetInterval\s*\(/g;
	while ((m = timer.exec(s))) {
		if (/registerInterval\s*\(\s*(window\.|activeWindow\.)?$/.test(s.slice(Math.max(0, m.index - 60), m.index))) continue;
		if (!/\bclearInterval\s*\(/.test(s)) console.log(at(m.index) + " setInterval without registerInterval or clearInterval");
	}
	const listener = /\b(document|window|activeDocument|activeWindow|body|doc|win)\.addEventListener\s*\(/g;
	while ((m = listener.exec(s))) {
		if (!/\bremoveEventListener\s*\(/.test(s)) console.log(at(m.index) + " listener on " + m[1] + " without registerDomEvent or removeEventListener");
	}
}
')
if [ -n "$leaks" ]; then
	printf '%s\n' "$leaks"
	warn "timers or global listeners may survive unload; use registerInterval/registerDomEvent"
fi

step "Startup work"
# onload runs at every app start, on mobile too. Walking the whole vault belongs
# in onLayoutReady, an event or the view, not directly in onload (from v9).
# Calls inside a callback, arrow function or method defined in onload are not counted.
startup=$(printf '%s\n' "$srcfiles" | node -e '
const fs = require("fs");
const walk = /\.(getFiles|getMarkdownFiles|getAllLoadedFiles)\s*\(/g;
function close(s, i) { // s[i] is "{": index after its matching "}"
	let d = 0;
	for (let j = i; j < s.length; j++) {
		const c = s[j];
		if (c === "{") d++;
		else if (c === "}" && --d === 0) return j + 1;
	}
	return s.length;
}
function nested(body) { // [start, end) ranges of functions defined inside body
	const out = [];
	let m;
	const arrow = /=>\s*/g;
	while ((m = arrow.exec(body))) {
		const i = m.index + m[0].length;
		if (body[i] === "{") { out.push([i, close(body, i)]); continue; }
		let d = 0, j = i;
		for (; j < body.length; j++) {
			const c = body[j];
			if ("([{".includes(c)) d++;
			else if (")]}".includes(c)) { if (d === 0) break; d--; }
			else if ((c === "," || c === ";") && d === 0) break;
		}
		out.push([i, j]);
	}
	const fn = /\bfunction\b[^{]*\{|[,{]\s*(async\s+)?(?!(if|for|while|switch|catch|with)\b)\w+\s*\([^()]*\)\s*\{/g;
	while ((m = fn.exec(body))) { const i = m.index + m[0].length - 1; out.push([i, close(body, i)]); }
	return out;
}
for (const f of fs.readFileSync(0, "utf8").split("\n").filter(Boolean)) {
	const s = fs.readFileSync(f, "utf8");
	const head = /\b(async\s+)?onload\s*\(\s*\)\s*(:\s*[\w<>]+\s*)?\{/g;
	let h;
	while ((h = head.exec(s))) {
		const start = h.index + h[0].length - 1, end = close(s, start);
		const body = s.slice(start + 1, end - 1), skip = nested(body);
		let m;
		walk.lastIndex = 0;
		while ((m = walk.exec(body))) {
			if (skip.some(([a, b]) => m.index >= a && m.index < b)) continue;
			console.log(f + ":" + s.slice(0, start + 1 + m.index).split("\n").length + " " + m[1] + "() directly in onload");
		}
	}
}
')
if [ -n "$startup" ]; then
	printf '%s\n' "$startup"
	warn "onload walks the vault at every start; move it to onLayoutReady, the view or an event"
fi

step "Privacy"
set +e
git grep -nIF "${HOME:?HOME must be set}/" -- .
status=$?
set -e
case $status in
	0) fail "tracked files contain this machine's home path" ;;
	1) ;;
	*) fail "git grep failed (status $status)" ;;
esac
tracked=$(git ls-files -- data.json "$dir/data.json")
[ -z "$tracked" ] || fail "tracked data.json holds user settings: $tracked"

if [ "$release" = 1 ]; then
	step "Release $version"
	command -v gh >/dev/null || fail "gh is required for --release"
	gh release view "$version" --json tagName >/dev/null 2>&1 ||
		fail "no GitHub release tagged exactly $version (no 'v' prefix)"
	[ "$(gh release view "$version" --json isDraft -q .isDraft)" = false ] || fail "release $version is still a draft"
	assets=$(gh release view "$version" --json assets -q '.assets[].name')
	need="main.js manifest.json"
	[ -f "$dir/styles.css" ] && need="$need styles.css"
	for a in $need; do
		printf '%s\n' "$assets" | grep -qx "$a" || fail "release $version lacks asset $a"
	done
	tmp=$(mktemp -d)
	trap 'rm -rf "$tmp"' EXIT
	gh release download "$version" -p manifest.json -D "$tmp"
	[ "$(jq -r .version "$tmp/manifest.json")" = "$version" ] || fail "released manifest.json has another version"
	rm -rf "$tmp"
	# Size against the previous release: a goal to hold, not a limit.
	asset_size() { gh release view "$1" --json assets -q '.assets[] | select(.name == "main.js") | .size'; }
	now=$(asset_size "$version")
	prev=$(gh release list --limit 30 --json tagName,isDraft -q "[.[] | select(.isDraft | not) | .tagName | select(. != \"$version\")][0] // \"\"")
	if [ -n "$prev" ] && was=$(asset_size "$prev") && [ -n "$was" ] && [ "$was" -gt 0 ]; then
		pct=$(( (now - was) * 100 / was ))
		printf 'Released main.js: %s bytes; %s had %s (%+d%%)\n' "$now" "$prev" "$was" "$pct"
		[ "$pct" -le 10 ] || warn "main.js grew $pct% since $prev; name the cause in the report"
	else
		printf 'Released main.js: %s bytes (no earlier release with a main.js to compare)\n' "$now"
	fi
fi

printf '\nObsidian plugin check passed (%s warning(s)).\n' "$warnings"
