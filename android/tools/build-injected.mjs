// Bundles the desktop injected/ scripts unchanged into standalone IIFE files for the Android app.
// Same as ios/tools/build-injected.mjs (virtual entry that imports `main` and calls it, `@injected`
// alias), without the iOS-only DeepSeek web entries; target is a current Chromium WebView.
import { readFileSync, mkdirSync } from "node:fs";
import { dirname, resolve, join } from "node:path";
import { fileURLToPath } from "node:url";
import { build } from "esbuild";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const injected = resolve(root, "injected");
const out = resolve(process.argv[2]);
const entries = JSON.parse(readFileSync(join(injected, "entries.json"), "utf8"));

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
    target: ["chrome90"],
    minify: false,
    legalComments: "none",
    outfile: join(out, `${name}.js`),
    plugins: [alias],
    logLevel: "warning",
  });
  console.log(`built ${name}.js`);
}
