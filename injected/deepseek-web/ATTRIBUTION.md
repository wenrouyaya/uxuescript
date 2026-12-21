# DeepSeek 网页版求解器（iOS 1.2 Beta 移植来源）

本目录的脚本原样取自 Nuwanda218/uxuescript 分支 `feat/nuwanda-web-solver`
（上游 PR unraous/uxuescript#61，作者 nuwanda <2411818308@qq.com>，许可证 GPL-3.0，与本仓库相同），
最后一次修改本目录的提交为 21f742b5ce158441dec065d07640207c5e905eda，移植时分支 HEAD 为 33107a7。

- `adapter-core/`：DeepSeek 网页适配器运行时（来源记录见 `adapter-core/UPSTREAM.md`，逐文件保持原样）。
- `adapter.js`、`bootstrap.js`、`authentication.js`：原作者的宿主入口、文档级控制器与登录检查，逐字节保持原样。

uXueScript iOS 不改动这些文件；iOS 侧的宿主（独立的 WKWebView、请求握手 start/read/ack/cancel、
超时与兜底）在 `ios/uXueScript/DeepSeek/` 中用 Swift 重写，对应原分支的
`src-tauri/src/app/webview/deepseek*`、`src-tauri/src/core/quiz/web/deepseek.rs` 与 `src-tauri/src/config/solver.rs`。
