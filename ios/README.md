# uXueScript for iOS

Native SwiftUI port of the desktop app. The course automation scripts in `injected/` run unchanged
inside `WKWebView`; the Rust backend (quiz font decoding, batching, prompts, model protocols,
rate-limit pool, task/exam state, course status) is reimplemented in Swift.

Upstream baseline: unraous/uxuescript **v2.6.1** (928f780) for the injected scripts since 1.3 Beta (38) — only
v2.6.1's injected-script changes were taken (iframe-init.js, questions/extract.js, questions/folio.js; PR #78 /
issue #77); its other changes are desktop version bumps / release notes. Prompts, table and provider presets are
unchanged since v2.6.0. `config/build.json` (= the app's 「脚本版本」) is 2.6.1.

- Tabs: 课程 (学习通 web view, account switcher, back/forward/home/reload/zoom), 进度, AI 设置, 设置, 日志.
- Minimum iOS 26.0 (app and Live Activity extension). Built with Xcode 26 / iOS 26 SDK; the native
  UI uses Liquid Glass directly (glass cards, glass buttons, tab bar minimise, scroll edge effects).
- API keys are stored in the iOS Keychain (file fallback). Each account has its own persistent website data store.
- Live Activity / Dynamic Island (widget extension `LiveActivity.appex`, bundle id
  `top.wenrouyaya.uxs.LiveActivity`): shows AI answering progress (account, 章节测验/作业/考试,
  questions and batches done, elapsed time) from the moment a real quiz/homework/exam solve starts
  calling the model, then 已完成 / failure summary for a few minutes. 测试连接 does not show it.
  Overlapping solves of several accounts share one activity. It does not keep the app running.
- Dark mode: the native UI follows the system appearance (semantic colours); 学习通 pages are shown as served.

## Build

```bash
ios/tools/prepare.sh          # bundles injected/ scripts (esbuild) and copies prompts/table/providers
cd ios && xcodegen generate
xcodebuild -project uXueScript.xcodeproj -scheme uXueScript -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

CI (`.github/workflows/ios.yml`) builds an unsigned IPA artifact `uXueScript-ipa`; sign it yourself
(e.g. with your Apple ID in Sideloadly/AltStore) before installing. The IPA contains an app
extension (`Payload/uXueScript.app/PlugIns/LiveActivity.appex`); the signer must sign it too, and a
free Apple ID uses one extra App ID for it.

## iOS limits

iOS pauses background apps. Keep the app in the foreground while a course runs (the screen is kept
awake automatically); the optional background keep-alive plays silent audio but iOS may still pause
web content. A Live Activity can only be started while the app is in the foreground; a solve that
begins in the background gets its activity when the app is opened again. The desktop self-updater,
window management and themes are not part of the iOS app.

License: GPL-3.0-only, same as the upstream project.
