// Standard build for an Obsidian plugin (obsidian-plugin skill). Copy it to
// scripts/build.mjs and keep it as it is. In package.json:
//   "build": "tsc --noEmit && node scripts/build.mjs"
//   "dev":   "node scripts/build.mjs --dev"
import { build } from "esbuild";
import { builtinModules } from "node:module";

const production = !process.argv.includes("--dev");
await build({
  entryPoints: ["src/main.ts"],
  bundle: true,
  format: "cjs",
  platform: "browser",
  target: "es2020",
  outfile: "main.js",
  // Obsidian provides these at runtime: a bundled copy is dead weight, and a
  // second CodeMirror breaks editor extensions. Node's own modules stay
  // external for a desktop-only plugin that calls a CLI.
  external: [
    "obsidian",
    "electron",
    "@codemirror/*",
    "@lezer/*",
    ...builtinModules,
    ...builtinModules.map((name) => `node:${name}`),
  ],
  minify: production,
  sourcemap: production ? false : "inline",
  logLevel: "info",
});
