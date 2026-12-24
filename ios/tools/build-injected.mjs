// Bundles the desktop injected/ scripts unchanged into standalone IIFE files for
// the iOS app. Mirrors scripts/build-scripts.mjs (virtual entry that imports
// `main` and calls it, `@injected` alias), but uses esbuild so the iOS build
// does not need the full desktop toolchain.
import { readFileSync, mkdirSync } from "node:fs";
import { dirname, resolve, join } from "node:path";
import { fileURLToPath } from "node:url";
import { build } from "esbuild";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const injected = resolve(root, "injected");
const out = resolve(process.argv[2] ?? resolve(here, "../uXueScript/Resources/Scripts"));
const entries = JSON.parse(readFileSync(join(injected, "entries.json"), "utf8"));
// 1.2 Beta (27): the experimental DeepSeek web solver (injected/deepseek-web, ported unchanged from
// Nuwanda218 feat/nuwanda-web-solver). Loaded only into the separate DeepSeek web view, never into
// a 学习通 page; injected/entries.json stays upstream.
const iosEntries = {
  "deepseek-web-adapter": "deepseek-web/adapter.js",
  "deepseek-web-bootstrap": "deepseek-web/bootstrap.js",
  // 1.3 Beta (39): 「识别本页题目并作答」 — run once in the course page's main frame by the app
  // (UI/ManualAnswer.swift) when the user taps the toolbar button; never injected automatically.
  "manual-answer": "chaoxing/manual-answer.js",
};
for (const [name, source] of Object.entries(iosEntries)) {
  if (name in entries) throw new Error(`entry ${name} already in entries.json`);
  entries[name] = source;
}

const alias = {
  name: "injected-alias",
  setup(b) {
    b.onResolve({ filter: /^@injected\// }, (args) => ({
      path: resolve(injected, args.path.slice("@injected/".length)),
    }));
  },
};

mkdirSync(out, { recursive: true });
for (const [name, source] of Object.entries(entries)) {
  const modulePath = resolve(injected, source).replaceAll("\\", "/");
  await build({
    stdin: {
      contents: `import { main } from ${JSON.stringify(modulePath)};\nmain();\n`,
      resolveDir: injected,
      sourcefile: `${name}.entry.js`,
      loader: "js",
    },
    bundle: true,
    format: "iife",
    globalName: "uXueScript",
    target: ["safari16"],
    minify: false,
    legalComments: "none",
    outfile: join(out, `${name}.js`),
    plugins: [alias],
    logLevel: "warning",
  });
  console.log(`built ${name}.js`);
}
