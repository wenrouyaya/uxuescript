# uXueScript for iOS

Native SwiftUI port of the desktop app. The course automation scripts in `injected/` run unchanged
inside `WKWebView`; the Rust backend (quiz font decoding, batching, prompts, model protocols,
rate-limit pool, task/exam state, course status) is reimplemented in Swift.

- Tabs: 课程 (学习通 web view, account switcher, back/forward/home/reload/zoom), 进度, AI 设置, 设置, 日志.
- Minimum iOS 17. Built with Xcode 26 / iOS 26 SDK (Liquid Glass tab bar).
- API keys are stored in the iOS Keychain. Each account has its own persistent website data store.

## Build

```bash
ios/tools/prepare.sh          # bundles injected/ scripts (esbuild) and copies prompts/table/providers
cd ios && xcodegen generate
xcodebuild -project uXueScript.xcodeproj -scheme uXueScript -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

CI (`.github/workflows/ios.yml`) builds an unsigned IPA artifact `uXueScript-ipa`; sign it yourself
(e.g. with your Apple ID in Sideloadly/AltStore) before installing.

## iOS limits

iOS pauses background apps. Keep the app in the foreground while a course runs (the screen is kept
awake automatically); the optional background keep-alive plays silent audio but iOS may still pause
web content. The desktop self-updater, window management and themes are not part of the iOS app.

License: GPL-3.0-only, same as the upstream project.
