#!/usr/bin/env bash
# Copies the desktop app's model prompts, font hash table and provider presets, bundles the
# injected/ scripts (unchanged) and extracts the iOS ScrollFix user script, into
# android/app/src/main/assets/bundled so the Android app reuses exactly what iOS bundles.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
android="$(cd "$here/.." && pwd)"
root="$(cd "$android/.." && pwd)"
bundled="$android/app/src/main/assets/bundled"

rm -rf "$bundled"
mkdir -p "$bundled/Scripts" "$bundled/Prompts" "$bundled/Data"
cp "$root"/src-tauri/src/core/quiz/llm/prompts/*.txt "$bundled/Prompts/"
cp "$root/src-tauri/src/core/quiz/table.json" "$bundled/Data/"
cp "$root/src-tauri/src/config/llm/providers.default.json" "$bundled/Data/"

# ScrollFix.source (raw string literal between #""" and """#) — read-only use of the iOS source.
awk '/static let source = #"""/{f=1; next} /^"""#/{f=0} f' "$root/ios/uXueScript/Bridge/ScrollFix.swift" > "$bundled/Scripts/scroll-fix.js"
test -s "$bundled/Scripts/scroll-fix.js" || { echo "scroll-fix extraction failed"; exit 1; }

cd "$here"
if [ ! -d node_modules/esbuild ]; then
  npm install --no-audit --no-fund
fi
node build-injected.mjs "$bundled/Scripts"
for f in core work exam click-auto-login frame webview-log deepseek-web-adapter deepseek-web-bootstrap manual-answer; do
  test -s "$bundled/Scripts/$f.js" || { echo "missing $f.js"; exit 1; }
done
echo "Prepared Android resources (scripts $(node -p "require('$root/config/build.json').version"))"
ls -R "$bundled"
