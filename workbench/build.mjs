import { build } from "esbuild";
import { copyFile, mkdir, readFile, readdir, writeFile } from "node:fs/promises";
import path from "node:path";
import { fileURLToPath } from "node:url";

const root = path.dirname(fileURLToPath(import.meta.url));
process.chdir(root);
const result = await build({
  entryPoints: {
    app: "./src/main.ts",
    "markdown.worker": "./src/markdown.worker.ts",
    "editor.worker": "monaco-editor/editor/editor.worker.js",
    "ts.worker": "monaco-editor/language/typescript/ts.worker.js",
    "json.worker": "monaco-editor/language/json/json.worker.js",
    "html.worker": "monaco-editor/language/html/html.worker.js",
    "css.worker": "monaco-editor/language/css/css.worker.js",
  },
  bundle: true,
  target: "chrome116",
  platform: "browser",
  format: "iife",
  outdir: "dist",
  minify: true,
  sourcemap: false,
  legalComments: "external",
  loader: { ".ttf": "file", ".svg": "dataurl", ".png": "dataurl" },
  assetNames: "[name]",
  treeShaking: true,
  metafile: true,
  write: false,
  logLevel: "info",
});
await mkdir("dist", { recursive: true });
for (const [key, metadata] of Object.entries(result.metafile.outputs)) {
  const external = metadata.imports.filter((dep) => dep.external && !dep.path.startsWith("data:"));
  if (external.length) throw new Error("External dependency in " + key);
}
// Keep stable names for the Rust asset map; never serve node_modules.
for (const file of result.outputFiles) await writeFile(file.path, file.contents);
await copyFile("index.html", "dist/index.html");
const packages = [
  "monaco-editor",
  "@xterm/xterm",
  "@xterm/addon-fit",
  "@xterm/addon-search",
  "@vscode/diff",
  "marked",
  "dompurify",
];
const licenses = await Promise.all(
  packages.map(async (name) => {
    const dir = path.join("node_modules", name);
    const license = (await readdir(dir)).find((file) => /^licen[cs]e(\.\w+)?$/i.test(file));
    if (!license) throw new Error("Missing third-party license for " + name);
    return name + "\n" + (await readFile(path.join(dir, license), "utf8"));
  }),
);
await writeFile("dist/THIRD_PARTY.txt", licenses.join("\n\n"));
