#!/usr/bin/env bash
# Copies the desktop app's model prompts, font hash table and provider presets, and bundles the
# injected/ scripts, into ios/uXueScript/Bundled so the iOS app reuses them unchanged.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
ios="$(cd "$here/.." && pwd)"
root="$(cd "$ios/.." && pwd)"
bundled="$ios/uXueScript/Bundled"

rm -rf "$bundled"
mkdir -p "$bundled/Scripts" "$bundled/Prompts" "$bundled/Data"
cp "$root"/src-tauri/src/core/quiz/llm/prompts/*.txt "$bundled/Prompts/"
cp "$root/src-tauri/src/core/quiz/table.json" "$bundled/Data/"
cp "$root/src-tauri/src/config/llm/providers.default.json" "$bundled/Data/"

cd "$here"
if [ ! -d node_modules/esbuild ]; then
  npm ci --no-audit --no-fund
fi
node build-injected.mjs "$bundled/Scripts"

version="$(node -p "require('$root/config/build.json').version")"
echo "$version" > "$ios/build/version.txt" 2>/dev/null || { mkdir -p "$ios/build"; echo "$version" > "$ios/build/version.txt"; }
echo "Prepared resources for version $version"
ls -R "$bundled"
