import Foundation

/// Every iOS build, newest first, for 设置 → 关于 → 版本更新历史 (and 「本次更新」 = the first entry's
/// `notes`). Build 20: a detailed record per build for diagnosing problems — date, commit, and grouped
/// items 新增 / 改进 / 修复 / 已知问题 (incl. builds that were unusable, what broke and where it was fixed).
/// Generated from the same source as CHANGELOG.md. Build 25: builds 1–25 are version 1.0, titled
/// 「1.0 (n)」; build 26: 1.1 (26); builds 27–30: 1.2 Beta (n); builds 31–36: 1.2 (n); builds 37–45: 1.3 Beta (n);
/// build 46 on: 1.3 (n) (48: 1.3.1, 49: 1.3.2, 50: 1.4, 57: 1.5, 58: 1.5.1, 59: 1.5.2, 60: 1.5.3, 61: 1.5.4, 62: 1.5.5, 63: 1.5.6, 64: 1.5.7, 65: 1.5.8, 66: 1.5.9, 67: 1.5.10, 68: 1.6, 69: 1.6.1, 70: 1.6.2, 71: 1.7 Beta, 72: 1.7 Beta 2, 73: 1.7 Beta 3, 74: 1.7 Beta 4, 75: 1.7 Beta 5, 76: 1.7, 77: 1.7.1, 78: 1.7.2, 79: 1.7.3, 80: 1.7.4 current) (the upstream script
/// version is shown separately in 关于 only). Pure data, unit-tested (every build 1…31 present, order,
/// dates, commits, sections, versions).
enum ReleaseSectionKind: String, CaseIterable {
    /// 1.3 Beta (38): `upstream` = changes taken from the upstream project (its own heading, e.g. 「同步上游 v2.6.1」).
    case added, improved, fixed, upstream, known

    var title: String {
        switch self {
        case .added: return "新增"
        case .improved: return "改进"
        case .fixed: return "修复"
        case .upstream: return "同步上游"
        case .known: return "已知问题"
        }
    }
}

struct ReleaseSection: Equatable {
    let kind: ReleaseSectionKind
    let items: [String]
    /// 1.3 Beta (38): a heading other than the kind's (「同步上游 v2.6.1」).
    var heading: String? = nil

    var title: String { heading ?? kind.title }
}

struct BuildRelease: Equatable {
    let build: Int
    /// Local date (Asia/Shanghai calendar day) the build was made, yyyy-MM-dd.
    let date: String
    /// Short hash of the commit the build was made from (branch `ios`).
    let commit: String
    /// Short summary (「本次更新」 shows the current build's, 2–4 lines).
    let notes: [String]
    /// Detailed items, in the order 新增 / 改进 / 修复 / 已知问题 (empty kinds left out).
    let sections: [ReleaseSection]

    /// 1.0 for builds 1–25, 1.1 for build 26, 1.2 Beta for 27–30, 1.2 for 31–36, 1.3 Beta for 37–45, 1.3 from build 46, 1.7 Beta for 71, 1.7 Beta 2 for 72, 1.7 Beta 3 for 73, 1.7 Beta 4 for 74, 1.7 Beta 5 for 75, 1.7 from 76, 1.7.4 from 80, 1.7.5 from 81, 1.7.6 from 82.
    var version: String { ReleaseHistory.version(ofBuild: build) }

    var title: String { "\(version) (\(build))" }

    /// 「2026年12月20日」
    var dateText: String {
        let parts = date.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return date }
        return "\(parts[0])年\(parts[1])月\(parts[2])日"
    }

    func items(_ kind: ReleaseSectionKind) -> [String] {
        sections.first { $0.kind == kind }?.items ?? []
    }
}

enum ReleaseHistory {
    static var current: BuildRelease { all[0] }

    /// App version of a build: 1.0 (builds 1–25), 1.1 (build 26), 1.2 Beta (builds 27–30), 1.2 (builds 31–36),
    /// 1.3 Beta (builds 37–45), 1.3 (builds 46–47), 1.3.1 (build 48), 1.3.2 (build 49), 1.4 (build 50), 1.4.1 (build 51), 1.4.2 (build 52), 1.4.3 (build 53), 1.4.4 (build 54), 1.4.5 (build 55), 1.4.6 (build 56), 1.5 (build 57), 1.5.1 (build 58), 1.5.2 (build 59), 1.5.3 (build 60), 1.5.4 (build 61), 1.5.5 (build 62), 1.5.6 (build 63), 1.5.7 (build 64), 1.5.8 (build 65), 1.5.9 (build 66), 1.5.10 (build 67), 1.6 (build 68), 1.6.1 (build 69), 1.6.2 (build 70), 1.7 Beta (build 71), 1.7 Beta 2 (build 72), 1.7 Beta 3 (build 73), 1.7 Beta 4 (build 74), 1.7 Beta 5 (build 75), 1.7 (build 76), 1.7.1 (build 77), 1.7.2 (build 78), 1.7.3 (build 79), 1.7.4 (build 80 on).
    static func version(ofBuild build: Int) -> String {
        if build >= 83 { return "1.7.7" }
        if build >= 82 { return "1.7.6" }
        if build >= 81 { return "1.7.5" }
        if build >= 80 { return "1.7.4" }
        if build >= 79 { return "1.7.3" }
        if build >= 78 { return "1.7.2" }
        if build >= 77 { return "1.7.1" }
        if build >= 76 { return "1.7" }
        if build >= 75 { return "1.7 Beta 5" }
        if build >= 74 { return "1.7 Beta 4" }
        if build >= 73 { return "1.7 Beta 3" }
        if build >= 72 { return "1.7 Beta 2" }
        if build >= 71 { return "1.7 Beta" }
        if build >= 70 { return "1.6.2" }
        if build >= 69 { return "1.6.1" }
        if build >= 68 { return "1.6" }
        if build >= 67 { return "1.5.10" }
        if build >= 66 { return "1.5.9" }
        if build >= 65 { return "1.5.8" }
        if build >= 64 { return "1.5.7" }
        if build >= 63 { return "1.5.6" }
        if build >= 62 { return "1.5.5" }
        if build >= 61 { return "1.5.4" }
        if build >= 60 { return "1.5.3" }
        if build >= 59 { return "1.5.2" }
        if build >= 58 { return "1.5.1" }
        if build >= 57 { return "1.5" }
        if build >= 56 { return "1.4.6" }
        if build >= 55 { return "1.4.5" }
        if build >= 54 { return "1.4.4" }
        if build >= 53 { return "1.4.3" }
        if build >= 52 { return "1.4.2" }
        if build >= 51 { return "1.4.1" }
        if build >= 50 { return "1.4" }
        if build >= 49 { return "1.3.2" }
        if build >= 48 { return "1.3.1" }
        if build >= 46 { return "1.3" }
        if build >= 37 { return "1.3 Beta" }
        if build >= 31 { return "1.2" }
        if build >= 27 { return "1.2 Beta" }
        return build == 26 ? "1.1" : "1.0"
    }

    /// The version the app shows (关于, 设置, 欢迎区, log) — 「1.2 (31)」 (「1.2 Beta (27)」 for 27–30). Info.plist
    /// keeps the numeric CFBundleShortVersionString ("1.2"); a build this table knows is named by it,
    /// anything else falls back to 「marketing (build)」.
    static func displayVersion(marketing: String, build: String) -> String {
        guard let number = Int(build), number >= 1 else { return "\(marketing) (\(build))" }
        let named = version(ofBuild: number)
        guard named.hasPrefix(marketing) else { return "\(marketing) (\(build))" }
        return "\(named) (\(number))"
    }

    /// Build 26: the commit shown for a build. The current entry is generated before its own commit
    /// exists, so its stored hash is the parent; the app CI built carries the real one in
    /// Info.plist (`UXSBuildCommit`) and that wins for the build that is running.
    static func shownCommit(for release: BuildRelease, runningBuild: Int?, runningCommit: String) -> String {
        let valid = runningCommit.range(of: "^[0-9a-f]{7,40}$", options: .regularExpression) != nil
        if release.build == runningBuild, valid { return String(runningCommit.prefix(7)) }
        return release.commit
    }

    static let all: [BuildRelease] = [
        // 1.7.7 (83): 后台音频稳定保活，并实时同步到锁屏/灵动岛。
        BuildRelease(
            build: 83, date: "2026-12-30", commit: "389db75",
            notes: [
                "后台音频 · 锁屏同步",
                "后台保活改用标准后台音频会话，切入后台继续播放，控制中心可正常播放与暂停",
                "音频被系统中断后自动恢复；恢复失败时实时活动提示回到 uXueScript 继续",
                "后台音频状态与锁屏、灵动岛实时同步，版本号升到 1.7.7 (83)",
            ],
            sections: [
                ReleaseSection(kind: .fixed, items: [
                    "修复切到后台后后台保活音频被暂停、课程视频停止刷新的问题：保活播放器改用非零音量输出与标准后台音频会话，不再被系统当作静音会话挂起。",
                    "应用进入后台时主动激活音频会话并确保播放器运行；音频线路变化、媒体服务重置或非系统中断导致的停止会自动拉起。",
                ]),
                ReleaseSection(kind: .improved, items: [
                    "后台保活接入锁屏与灵动岛实时活动：播放、系统中断、自动恢复、暂停与恢复失败状态实时同步；无法自动恢复时提示「后台音频已断开 · 回到 uXueScript 继续」，恢复后自动清除。",
                    "接入控制中心媒体控件与播放、暂停命令，控制中心状态与实际后台音频保持一致；与实验性混音播放协调音频会话优先级。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "后台音频依赖 iOS 系统音频会话：来电、Siri、闹钟等抢占期间会暂停，结束后自动恢复；若系统未允许自动恢复，将提示回到 uXueScript 继续。",
                ]),
            ],
        ),
        // 1.7.6 (82): 实验开关图标与下落动画、并发数指针整圈旋转、图标可见即播.
        BuildRelease(
            build: 82, date: "2026-12-30", commit: "5a9aad8",
            notes: [
                "实验开关 · 实时阶段 · 即视即播",
                "联网搜索与动态字体识别补上设置图标和下落式部件动画",
                "请求并发数指针蓄力后顺时针转满一整圈",
                "AI 调用实时显示联网搜索/动态字体解码并联动实时活动；图标可见即播，版本号升到 1.7.6 (82)",
            ],
            sections: [
                ReleaseSection(kind: .added, items: [
                    "DeepSeek「联网搜索」与「动态字体识别」两项实验开关加入设置图标：镜框与镜柄、文字气泡分别从上方落下并回弹，与抽屉内其他图标的分部件动效保持一致。",
                    "AI 调用实时显示工具阶段：应用内状态条与锁屏/灵动岛实时活动同步展示「联网搜索中」「正在解码动态字体」，并提示搜索完成、无结果、无需联网、工具不可用、识别完成或回退等真实结果；结束、失败或回退后自动回到思考/答题状态，不残留旧状态。",
                ]),
                ReleaseSection(kind: .improved, items: [
                    "「请求并发数」图标指针不再只轻轻摆动：蓄力后顺时针转满一整圈，再回弹停稳。",
                    "图标达到 60% 可见阈值即自动播放，滑动或惯性滚动经过时也会立即开始，不再等待滚动停止；屏幕外图标仍不提前播放。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "DeepSeek 联网搜索与动态字体识别仍为实验性能力，失败或超时自动回退普通模式与静态解密；具体表现待真机实测反馈。",
                    "后台保活音频在切到后台后可能被系统暂停，导致课程视频停止刷新；已在 1.7.7 (83) 修复。",
                ]),
            ],
        ),
        // 1.7.5 (81): DeepSeek 实验性联网搜索、动态字体本地识别兜底、普通请求临时错误重试。
        BuildRelease(
            build: 81, date: "2026-12-30", commit: "62e6490",
            notes: [
                "联网检索 · 字形自识别 · 断点续答",
                "内置 DeepSeek 新增实验性联网搜索，可按需搜索并自动回退普通答题",
                "动态混淆字体新增本地识别兜底，失败自动沿用原静态解密",
                "普通请求遇到临时网络错误自动退避重试，版本号升到 1.7.5 (81)",
            ],
            sections: [
                ReleaseSection(kind: .added, items: [
                    "内置 DeepSeek 服务商新增「联网搜索（实验）」开关：默认关闭，仅 DeepSeek 官方接口可用；模型自行判断是否搜索，搜索无结果、失败或工具不支持时自动按普通模式继续，连续失败则本次任务暂停联网。",
                    "新增「动态字体识别（实验）」开关：静态字体表未命中时，在本机用系统字形渲染与文字识别补全混淆字形；识别失败、超时或低置信度时不猜测，自动回退原静态解密结果。",
                    "普通请求遇到连接中断、超时、408、429 限流、500/502/503/504 等临时错误时自动退避重试，最多两次；额度不足、鉴权失败、内容审核与答案格式错误不重试。",
                ]),
                ReleaseSection(kind: .improved, items: [
                    "联网搜索与动态字体识别各自独立运行、互不阻塞：任一功能失败或超时只回退自身，另一项继续完成；旧配置、旧字体映射、答案缓存与 DeepSeek 网页版路由保持兼容。",
                    "设置页联网搜索说明标明实验性范围与可能的不完善情况；当前 DeepSeek 模型不是 deepseek-flash 时显示建议切换提示。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "DeepSeek 联网搜索为实验性能力：模型可能不发起搜索、搜索无结果或搜索失败，网页资料也可能过时或有误；会增加等待时间并可能产生额外调用费用。",
                    "动态字体识别依赖本机文字识别能力，对部分特殊字形、生僻字或艺术字形可能识别不出，此时按原静态解密结果继续，待真机实测反馈。",
                    "1.7.4 (80) 修复的自动答题完成判定与待批阅识别保持有效；不同机型灵动岛贴合与横屏布局仍待真机确认。",
                ]),
            ],
        ),
        // 1.7.4 (80): 自动答题整次完成判定，待批阅识别扩充到批阅 / 批改 / 评阅。
        BuildRelease(
            build: 80, date: "2026-12-29", commit: "43eeedf",
            notes: [
                "填答状态 · 完成判定归位",
                "修复自动答题提前显示「已填完」：本页填完不再视为整次任务结束",
                "待批阅识别覆盖批阅 / 批改 / 评阅及进行中写法",
                "版本号升到 1.7.4 (80)",
            ],
            sections: [
                ReleaseSection(kind: .fixed, items: [
                    "修复自动答题填写过程中提前显示「已填完」：章节测验重试、考试分页时仅更新已填题数，整次答题真正结束后才显示完成并收起。",
                    "自动答题填答提示的兜底超时不再误判为完成：未收到整次完成信号时只收起过程提示，不显示「已填完」。",
                    "待批阅识别扩展为「待批阅 / 待批改 / 待评阅」及「等待教师批阅 / 老师批改 / 教师评阅中」等写法，仍不匹配「已批阅」「批阅完成」。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "1.7.3 (79) 自动答题填写过程中可能提前显示「已填完」，实际仍在继续填题，已在 1.7.4 (80) 修复。",
                    "1.7.3 (79) 待批阅提示仅覆盖部分常见写法，更多写法已在 1.7.4 (80) 补齐。",
                    "不同机型灵动岛贴合、横屏 / 小高度屏幕布局及拖动实时的模糊与小球观感仍待真机确认。",
                    "1.5.10 (67) 图标原生下落的幅度与节奏仍待真机确认；1.5.6 (63) 灵动岛默认安全区显示、1.5 (57) 自动答题过程提示其余项目、1.4.3 (53) 图标观感与 1.4.4 (54) 右滑返回继续待真机反馈；本次更新不改变上述实测状态。",
                ]),
            ]),
        // 1.7.3 (79): 章节任务点显示待批阅时视为已处理并继续，不再等待完成标记。
        BuildRelease(
            build: 79, date: "2026-12-29", commit: "98e3109",
            notes: [
                "待批阅 · 自动续行",
                "章节任务点显示待批阅时视为已处理，继续下一个任务点",
                "仅识别明确待批阅提示 · 其余任务点保持原完成判定",
                "版本号升到 1.7.3 (79)",
            ],
            sections: [
                ReleaseSection(kind: .fixed, items: [
                    "修复章节任务点提交后等待老师批阅、平台长时间不显示完成导致自动运行停住：任务点容器或任务文档明确出现「待批阅 / 待教师批阅 / 等待批阅」时视为已处理，继续下一个任务点。",
                    "章节测验提交后若结果页或任务点显示待批阅，不再等待完成标记或触发结果等待超时。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "1.7.2 (78) 章节任务点提交后等待批阅时，自动运行可能停在完成标记等待，已在 1.7.3 (79) 修复。",
                    "1.7.3 (79) 自动答题填写过程中可能提前显示「已填完」，实际仍在继续填题，已在 1.7.4 (80) 修复。",
                    "1.7.3 (79) 待批阅提示仅覆盖部分常见写法，更多写法已在 1.7.4 (80) 补齐。",
                    "不同机型灵动岛贴合、横屏 / 小高度屏幕布局及拖动实时的模糊与小球观感仍待真机确认。",
                    "1.5.10 (67) 图标原生下落的幅度与节奏仍待真机确认；1.5.6 (63) 灵动岛默认安全区显示、1.5 (57) 自动答题过程提示其余项目、1.4.3 (53) 图标观感与 1.4.4 (54) 右滑返回继续待真机反馈；本次更新不改变上述实测状态。",
                ]),
            ]),
        // 1.7.2 (78): 修复账号页与 AI 模型行的滑动操作按钮被透明手势层遮挡。
        BuildRelease(
            build: 78, date: "2026-12-28", commit: "65a3f38",
            notes: [
                "滑动操作 · 点按即达",
                "账号页「备注 / 重命名 / 删除」与 AI 模型行滑动按钮恢复响应",
                "按钮区域优先接收点击 · 点击行内容才收回滑动按钮",
                "版本号升到 1.7.2 (78)",
            ],
            sections: [
                ReleaseSection(kind: .fixed, items: [
                    "修复设置 › 账号页滑动后「备注 / 重命名 / 删除」按钮无响应：按钮区域优先接收点击，点击行内容才收回滑动按钮。",
                    "同一滑动组件用于设置 › AI 设置的模型行，滑动「删除 / 重命名」一并恢复。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "1.7.2 (78) 章节任务点提交后等待批阅时，自动运行可能停在完成标记等待，已在 1.7.3 (79) 修复。",
                    "不同机型灵动岛贴合、横屏 / 小高度屏幕布局及拖动实时的模糊与小球观感仍待真机确认。",
                    "1.5.10 (67) 图标原生下落的幅度与节奏仍待真机确认；1.5.6 (63) 灵动岛默认安全区显示、1.5 (57) 自动答题过程提示其余项目、1.4.3 (53) 图标观感与 1.4.4 (54) 右滑返回继续待真机反馈；本次更新不改变上述实测状态。",
                ]),
            ]),
        // 1.7.1 (77): 课程封面账号胶囊整区可点，实时活动回前台自动恢复。
        BuildRelease(
            build: 77, date: "2026-12-28", commit: "c3cb8e2",
            notes: [
                "封面账号 · 整颗可点",
                "实时活动 · 回前台即恢复",
                "课程封面换号即时同步 · 暂停提示回前台自动清除，再切后台重新判定",
                "版本号升到 1.7.1 (77)",
            ],
            sections: [
                ReleaseSection(kind: .fixed, items: [
                    "课程封面右上角「课程」旁的账号胶囊改为整颗可点，点按即弹出账号列表；选择后封面、顶栏、课程网页与实时活动同步切换。",
                    "实时活动过期进入「已暂停」后，回到前台立即刷新当前任务与过期时间并清除暂停提示；再次切到后台按当前进度重新判断暂停，不再沿用旧状态。",
                    "实时活动进入过期状态后仍可继续接收更新；回前台无条件恢复正常进度显示。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "1.7.1 (77) 设置 › 账号页滑动「备注 / 重命名 / 删除」按钮被透明手势层遮挡无响应，已在 1.7.2 (78) 修复。",
                    "不同机型灵动岛贴合、横屏 / 小高度屏幕布局及拖动实时的模糊与小球观感仍待真机确认。",
                    "1.5.10 (67) 图标原生下落的幅度与节奏仍待真机确认；1.5.6 (63) 灵动岛默认安全区显示、1.5 (57) 自动答题过程提示其余项目、1.4.3 (53) 图标观感与 1.4.4 (54) 右滑返回继续待真机反馈；本次更新不改变上述实测状态。",
                ]),
            ]),
        // 1.7 (76): 1.7 正式版，欢迎页焕新定型，收拢节奏三档可选。
        BuildRelease(
            build: 76, date: "2026-12-27", commit: "eb941b3",
            notes: [
                "欢迎页焕新 · 收拢节奏自定",
                "紧凑锁屏排版 · 上下滑跟手成球 · 模糊汇入灵动岛",
                "设置 › 欢迎区与外观新增「欢迎页收拢速度」· 更快 / 标准 / 更慢，默认标准",
                "版本号升到 1.7 (76)",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "欢迎页采用紧凑锁屏排版：时钟、日期、欢迎语与账号胶囊收紧，今日卡片上移贴近账号，数据层级更集中。",
                    "上下滑拖动按手指方向实时位移，页面渐进模糊并收缩为小球，小球随手指移动；松手过阈值弹簧汇入灵动岛，未过阈值回弹复位。",
                    "设置 › 欢迎区与外观新增「欢迎页收拢速度」：更快 / 标准 / 更慢三档，按页面高度比例对称控制上下滑收拢进度；轻滑只轻微模糊，拖到上下半程才完全成球。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "1.7 (76) 课程封面账号胶囊点击区域不完整，且实时活动回到前台后仍停在「已暂停」，已在 1.7.1 (77) 修复。",
                    "不同机型灵动岛贴合、横屏 / 小高度屏幕布局及拖动实时的模糊与小球观感仍待真机确认。",
                    "1.5.10 (67) 图标原生下落的幅度与节奏仍待真机确认；1.5.6 (63) 灵动岛默认安全区显示、1.5 (57) 自动答题过程提示其余项目、1.4.3 (53) 图标观感与 1.4.4 (54) 右滑返回继续待真机反馈；本次更新不改变上述实测状态。",
                ]),
            ]),
        // 1.7 Beta 5 (75): 新增三档「欢迎页收拢速度」，按屏高比例对称控制上下滑收拢节奏。
        BuildRelease(
            build: 75, date: "2026-12-27", commit: "ee59f43",
            notes: [
                "欢迎页跟手 · 收拢节奏可选",
                "新增「欢迎页收拢速度」三档 · 更快 / 标准 / 更慢，默认标准",
                "按屏高比例对称控制上下滑 · 轻滑只轻微模糊，拖到上下半程才完全成球",
                "版本号升到 1.7 Beta 5 (75)",
            ],
            sections: [
                ReleaseSection(kind: .added, items: [
                    "设置 › 欢迎区与外观新增「欢迎页收拢速度」菜单，提供「更快」「标准」「更慢」三档，默认「标准」。",
                ]),
                ReleaseSection(kind: .improved, items: [
                    "收拢距离改为按页面高度比例计算，上滑与下滑按各自方向对称生效：更快约 0.28 屏高、标准约 0.46 屏高、更慢约 0.64 屏高完成收拢。",
                    "拖动中页面的模糊收缩、小球出现与完全成形节奏随档位分层；轻滑阶段只轻微模糊收缩，不提前成球。",
                    "方向跟手位移、松手弹簧入岛、未过阈值回弹与紧凑锁屏排版保持不变。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "不同机型灵动岛贴合、横屏 / 小高度屏幕布局及拖动实时的模糊与小球观感仍待真机确认。",
                    "1.5.10 (67) 图标原生下落的幅度与节奏仍待真机确认；1.5.6 (63) 灵动岛默认安全区显示、1.5 (57) 自动答题过程提示其余项目、1.4.3 (53) 图标观感与 1.4.4 (54) 右滑返回继续待真机反馈；本次更新不改变上述实测状态。",
                ]),
            ]),
        // 1.7 Beta 4 (74): 欢迎页上下滑实时跟手，拖动中模糊成球并跟随手指方向，松手弹簧汇入灵动岛。
        BuildRelease(
            build: 74, date: "2026-12-27", commit: "48b265d",
            notes: [
                "欢迎页转场 · 真跟手成球",
                "上下滑实时跟随手指方向 · 模糊收束成球，松手弹簧汇入灵动岛",
                "上滑向上、下滑向下，方向与手势一致；未过阈值回弹复位",
                "版本号升到 1.7 Beta 4 (74)",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "上下滑拖动改为实时跟手：页面与模糊小球按手指方向上下位移，不再共用同一套向上收拢动画。",
                    "拖动过程中页面渐进模糊并收缩为模糊小球，小球随手指方向移动；松手过阈值后改用弹簧把小球送入灵动岛正中融合，未过阈值弹簧回位。",
                    "工作区交接跟随小球吸附节奏，保留紧凑锁屏排版与 0.22 秒层淡出。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "1.7 Beta 4 收拢过于灵敏、轻滑即成球，且未提供收拢节奏选择，已在 1.7 Beta 5 (75) 修复。",
                    "不同机型灵动岛贴合、横屏 / 小高度屏幕布局及拖动实时的模糊与小球观感仍待真机确认。",
                    "1.5.10 (67) 图标原生下落的幅度与节奏仍待真机确认；1.5.6 (63) 灵动岛默认安全区显示、1.5 (57) 自动答题过程提示其余项目、1.4.3 (53) 图标观感与 1.4.4 (54) 右滑返回继续待真机反馈；本次更新不改变上述实测状态。",
                ]),
            ]),
        // 1.7 Beta 3 (73): 欢迎页紧凑锁屏排版，今日卡片上移贴近账号；拖动实时模糊成球汇入灵动岛，转场提速。
        BuildRelease(
            build: 73, date: "2026-12-27", commit: "e48e567",
            notes: [
                "欢迎页焕新 · 一屏入境",
                "锁屏排版收紧 · 今日大卡片上移贴近账号胶囊，重心集中，层级更利落",
                "拖动实时模糊成球 · 上下滑统一汇入灵动岛，松手即达工作区",
                "转场提纯提速，版本号升到 1.7 Beta 3 (73)",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "欢迎页采用紧凑锁屏布局：时钟缩小，日期胶囊、欢迎语与账号胶囊收紧，间距更紧凑。",
                    "今日卡片上移紧贴账号胶囊，字号与进度环放大，标题、学习时长、统计与课程区层级更清晰。",
                    "上滑与下滑拖动过程中页面实时渐进模糊，缩成模糊小球并向灵动岛正中靠拢；松手过阈值即完成融合，未过阈值弹簧复位。",
                    "收拢与工作区入场节奏压缩：松手后约 0.5 秒内呈现进度页，约 0.75 秒内基本稳定。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "1.7 Beta 3 上滑与下滑共用同一个向上收拢动画、拖动缺少方向跟手与实时渲染，已在 1.7 Beta 4 (74) 修复。",
                    "不同机型灵动岛贴合、横屏 / 小高度屏幕布局及拖动实时的模糊与小球观感仍待真机确认。",
                    "1.5.10 (67) 图标原生下落的幅度与节奏仍待真机确认；1.5.6 (63) 灵动岛默认安全区显示、1.5 (57) 自动答题过程提示其余项目、1.4.3 (53) 图标观感与 1.4.4 (54) 右滑返回继续待真机反馈；本次更新不改变上述实测状态。",
                ]),
            ]),
        // 1.7 Beta 2 (72): 上下滑收拢加入渐进模糊与灵动岛融合小球，底部移除主按钮。
        BuildRelease(
            build: 72, date: "2026-12-27", commit: "f5920e3",
            notes: [
                "欢迎页转场 · 模糊入岛",
                "上下滑收起加入渐进模糊，页面收成柔光小球融入灵动岛",
                "底部移除主按钮，仅保留「上滑进入」提示，操作更干净",
                "版本号升到 1.7 Beta 2 (72)",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "上下滑转场加入渐进模糊：页面向灵动岛收拢时逐步柔化，收束为模糊小球并融入灵动岛。",
                    "底部操作区精简：移除「进去看看」主按钮，仅保留「上滑进入」提示与后台保活状态行。",
                    "上滑与下滑沿用同一套收拢节奏，随后分层展开进度页。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "1.7 Beta 2 欢迎页排版松散、卡片偏下，上滑与下滑拖动缺少实时模糊、小球在松手后才出现且转场偏慢，已在 1.7 Beta 3 (73) 修复。",
                    "不同机型灵动岛贴合与横屏 / 小高度屏幕布局仍待真机确认。",
                    "1.5.10 (67) 图标原生下落的幅度与节奏仍待真机确认；1.5.6 (63) 灵动岛默认安全区显示、1.5 (57) 自动答题过程提示其余项目、1.4.3 (53) 图标观感与 1.4.4 (54) 右滑返回继续待真机反馈；本次更新不改变上述实测状态。",
                ]),
            ]),
        // 1.7 Beta (71): 欢迎区重做 — 锁屏式层级、今日玻璃小组件、上下滑进入并收拢至灵动岛。
        BuildRelease(
            build: 71, date: "2026-12-27", commit: "dee48aa",
            notes: [
                "欢迎区焕新 · 一屏入境",
                "锁屏式时钟、账号状态与今日学习玻璃小组件重排，主次更清晰",
                "上下滑或点按进入工作区，页面向灵动岛收拢后再分层展开",
                "动效与触感统一升级；1.7 Beta 阶段持续观察真机表现",
                "版本号升到 1.7 Beta (71)",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "欢迎区采用新排版：大时钟与日期胶囊作为主视觉，欢迎语收为两行副标题。",
                    "今日卡片以学习时长为主指标，课程进度环、完成章节、自动答题与当前课程分层呈现。",
                    "账号胶囊加入运行状态脉冲点，底部仅保留主按钮与轻量状态信息。",
                    "支持上滑、下滑与按钮进入工作区；进入时页面向顶部灵动岛区域收拢，再分层显示进度页。",
                    "统一使用弹簧与触感反馈，保留减弱动态效果与动画速度设置。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "1.7 Beta 欢迎区新排版获认可；转场缺少模糊、底部主按钮无响应，已在 1.7 Beta 2 (72) 修复。",
                    "不同机型灵动岛贴合与横屏 / 小高度屏幕布局仍待真机确认；1.5.10 (67) 图标原生下落的幅度与节奏仍待真机确认；1.5.6 (63) 灵动岛默认安全区显示、1.5 (57) 自动答题过程提示其余项目、1.4.3 (53) 图标观感与 1.4.4 (54) 右滑返回继续待真机反馈；本次更新不改变上述实测状态。",
                ]),
            ]),
        BuildRelease(
            build: 70, date: "2026-12-26", commit: "45fa6c5",
            notes: [
                "信息呈现优化 · 全场景一屏读懂",
                "应用介绍、使用说明与提示信息完成梳理，关键能力与使用边界更清晰",
                "既有功能、默认值与交互保持不变",
                "版本号升到 1.6.2 (70)",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "关于 › 功能介绍、使用说明、设置说明与提示信息完成统一梳理，表述更清晰。",
                    "原有功能、默认值、风险提示与交互逻辑保持不变。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "1.5.10 (67) 图标原生下落的幅度与节奏仍待真机确认；1.5.6 (63) 灵动岛默认安全区显示、1.5 (57) 自动答题过程提示其余项目、1.4.3 (53) 图标观感与 1.4.4 (54) 右滑返回继续待真机反馈；本次更新不改变上述实测状态。",
                ]),
            ]),
        BuildRelease(
            build: 69, date: "2026-12-26", commit: "d724c01",
            notes: [
                "全面焕新 · 一屏读懂",
                "每一句，都为快速理解而写；设置、说明与更新历史气质统一",
                "能力清晰呈现，体验始终如一；功能与默认值保持不变",
                "版本号升到 1.6.1 (69)",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "界面表达整体进阶：短句更有力，术语更精准，阅读路径更顺。",
                    "能力与边界完整保留，默认值、风险提示与交互逻辑不变。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "1.5.10 (67) 图标原生下落的幅度与节奏仍待真机确认；1.5.6 (63) 灵动岛默认安全区显示、1.5 (57) 自动答题过程提示其余项目、1.4.3 (53) 图标观感与 1.4.4 (54) 右滑返回继续待真机反馈；本次更新不改变上述实测状态。",
                ]),
            ]),
        BuildRelease(
            build: 68, date: "2026-12-26", commit: "695be48",
            notes: [
                "界面升级 · 清晰落位",
                "设置、说明与版本记录一屏读懂，表达更轻、更准",
                "功能、默认值与交互逻辑保持不变",
                "版本号升到 1.6 (68)",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "应用内说明与版本记录统一升级，信息层级更清晰，原有功能与默认值保持不变。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "1.5.10 (67) 图标原生下落的幅度与节奏仍待真机确认；1.5.6 (63) 灵动岛默认安全区显示、1.5 (57) 自动答题过程提示其余项目、1.4.3 (53) 图标观感与 1.4.4 (54) 右滑返回继续待真机反馈；本次更新不改变上述实测状态。",
                ]),
            ]),
        BuildRelease(
            build: 67, date: "2026-12-26", commit: "5565b75",
            notes: [
                "分层落位 · 节奏归位",
                "原生下落嵌入分部件内部，落地回弹，节奏统一",
                "圆角徽标保持静止，取消整图外移；「本地答案缓存」「已缓存」「视频」延续原有下落",
                "版本号升到 1.5.10 (67)",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "14 个抽屉内容行图标补齐原生下落：主形状完整起步，弹簧回位并保留原有细节动作。",
                ]),
                ReleaseSection(kind: .fixed, items: [
                    "移除整图外移与描线期位移，解决 1.5.9 (66) 分部件动画缺失、碎片悬空的问题。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "各图标下落幅度与节奏待真机确认；1.5.6 (63) 灵动岛安全区显示、1.5 (57) 自动答题过程提示其余项目、1.4.3 (53) 图标观感与 1.4.4 (54) 右滑返回仍待真机反馈。",
                ]),
            ]),
        BuildRelease(
            build: 66, date: "2026-12-26", commit: "9893b8a",
            notes: [
                "完整图形 · 干净落位",
                "「本地答案缓存」「已缓存」「视频」延续原有分部件下落",
                "消除空白徽标与白色碎片越界，可见区域门控保持",
                "版本号升到 1.5.9 (66)",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "图标以完整静止图形在 28 pt 徽标内从上方落位，徽标背景不动。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "只保留完整图形下落导致原有分部件动画缺失，已在 1.5.10 (67) 恢复。",
                ]),
            ]),
        BuildRelease(
            build: 65, date: "2026-12-26", commit: "ae5d46e",
            notes: [
                "图形独立 · 落点精准",
                "与「本地答案缓存」同款下落感，已有下落图标不叠加第二层",
                "移除整枚徽标位移，保留可见区域触发",
                "版本号升到 1.5.8 (65)",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "抽屉行图标图形从上方落进徽标并回弹，避免重复下落。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "描线过程中图形外移导致白色碎片悬在徽标外，已在 1.5.9 (66) 修正。",
                ]),
            ]),
        BuildRelease(
            build: 64, date: "2026-12-26", commit: "558c8c2",
            notes: [
                "错落入场 · 回弹归位",
                "原有图标与分部件动画保留，抽屉标题保持静止",
                "关闭「图标动效」「全部动画」或开启「减弱动态效果」时保持静止，布局不变",
                "版本号升到 1.5.7 (64)",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "抽屉内容行加入分层落位与回弹，图标与文字节奏统一。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "整枚徽标位移造成部分图标反复抽动，已在 1.5.8 (65) 修正。",
                ]),
            ]),
        BuildRelease(
            build: 63, date: "2026-12-26", commit: "51e25c6",
            notes: [
                "安全边界 · 完整呈现",
                "移除左右与底部自定义内容边距，圆角、进度条完整呈现",
                "暂停、等待确认、后台中断提示继续收在卡片内部",
                "锁屏、紧凑态、最小态、图标与 SF Symbols 保持不变",
                "版本号升到 1.5.6 (63)",
            ],
            sections: [
                ReleaseSection(kind: .fixed, items: [
                    "恢复卡片水平内边距 10、垂直 6、圆角 16，底部裁切问题回落至已验证几何。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "灵动岛默认安全区显示仍待真机确认。",
                ]),
            ]),
        BuildRelease(
            build: 62, date: "2026-12-26", commit: "0c40f29",
            notes: [
                "高度收敛 · 圆角完整",
                "暂停、等待确认与后台中断提示并入原有信息行，不再追加第五行",
                "圆角 24、垂直内边距 7，进度条与圆角完整呈现",
                "版本号升到 1.5.5 (62)",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "四类状态共用同一卡片高度，视觉稳定；锁屏与所有图标、颜色、SF Symbols 保持不变。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "真机底部圆角仍有裁切，已在 1.5.6 (63) 恢复默认安全区。",
                ]),
            ]),
        BuildRelease(
            build: 61, date: "2026-12-26", commit: "3cb14c8",
            notes: [
                "视野拓展 · 版面贴合",
                "自定义内容边距，左侧图标、右侧计时与卡片边缘对齐",
                "圆角加大，文字与进度条完整显示，不遮字体",
                "版本号升到 1.5.4 (61)",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "灵动岛卡片几何放大，锁屏与图标、颜色、SF Symbols 保持不变。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "真机底部圆角出现裁切，已在 1.5.5 (62) 收回安全高度。",
                ]),
            ]),
        BuildRelease(
            build: 60, date: "2026-12-25", commit: "5dbd56c",
            notes: [
                "信息归并 · 轻盈收束",
                "课程、作业、考试、识别题目卡片统一收紧高度与行距，暂停与等待确认完整显示",
                "课程名、章节、任务点、视频进度、批次、题号、已答与还差、识别题数完整保留",
                "版本号升到 1.5.3 (60)",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "灵动岛卡片信息密度提升，圆角裁切收敛；锁屏与图标保持不变。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "真机卡片仍偏小，已在 1.5.4 (61) 缩小内容边距。",
                ]),
            ]),
        BuildRelease(
            build: 59, date: "2026-12-25", commit: "6f2f307",
            notes: [
                "卡片秩序 · 一屏尽览",
                "锁屏保持原排版；紧凑态保留左图标右题号，最小态隐去圆环只留阶段图标",
                "所有上灵动岛的实时活动统一新排版，图标、颜色、SF Symbols 沿用 1.5.1 (58)",
                "版本号升到 1.5.2 (59)",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "灵动岛展开态统一卡片布局，信息层次更清晰。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "底部信息行在真机造成圆角裁切，已在 1.5.3 (60) 并入标题行与胶囊。",
                ]),
            ]),
        BuildRelease(
            build: 58, date: "2026-12-25", commit: "d872262",
            notes: [
                "手动作答 · 状态在线",
                "识别中、AI 思考中、填写答案、已完成全阶段呈现于锁屏与灵动岛",
                "显示当前题号、总题数与已答题数，完成后汇总已答与需人工处理题数",
                "新增识别中与 AI 思考中图标，填写与题号复用系统 SF Symbols",
                "版本号升到 1.5.1 (58)",
            ],
            sections: [
                ReleaseSection(kind: .added, items: [
                    "手动作答题流完整接入实时活动与后台保活。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "灵动岛仍为旧信息布局，已在 1.5.2 (59) 改为卡片信息风。",
                ]),
            ]),
        BuildRelease(
            build: 57, date: "2026-12-25", commit: "6242a74",
            notes: [
                "思考可见 · 进度了然",
                "思考过程按批次分组，保留约 6 万字，解析更多服务商字段并区分整理答案阶段",
                "新增五个过程显示开关：自动提示、自动思考、批次答案、填写进度、详细思考流",
                "版本号升到 1.5 (57)",
            ],
            sections: [
                ReleaseSection(kind: .added, items: [
                    "自动答题全过程可视化，状态分层呈现。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "自动答题过程提示的其余项目待真机确认。",
                ]),
            ]),
        BuildRelease(
            build: 56, date: "2026-12-25", commit: "17691a4",
            notes: [
                "单层玻璃 · 表达干净",
                "文本题提示词收紧，回答仅保留可直接填写的答案正文",
                "填充前清理「此问题可以……」「回答如下：」等铺垫，旧缓存同步清洗",
                "版本号升到 1.4.6 (56)",
            ],
            sections: [
                ReleaseSection(kind: .fixed, items: [
                    "双层玻璃、答案铺垫与缓存旧文案一次性清理。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "设置二级菜单与学习总览双层玻璃已解；文本答案观感待真机确认。",
                ]),
            ]),
        BuildRelease(
            build: 55, date: "2026-12-25", commit: "664618c",
            notes: [
                "悬浮状态 · 一触即达",
                "思考内容可实时展开查看，完成后可回看答案与解析",
                "切换设置、AI、进度、日志、课程封面时胶囊按页面空位停靠",
                "作答完成自动回到课程网页并询问是否提交",
                "版本号升到 1.4.5 (55)",
            ],
            sections: [
                ReleaseSection(kind: .added, items: [
                    "手动作答悬浮层与流式思考面板上线，作答完成自动回到课程页并确认提交。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "悬浮层与思考面板在真机上的排版仍待确认；双层玻璃已在 1.4.6 (56) 处理。",
                ]),
            ]),
        BuildRelease(
            build: 54, date: "2026-12-25", commit: "5389d93",
            notes: [
                "原生导航 · 顺滑返回",
                "左缘右滑与原生返回键一并恢复，自绘顶栏不再隐藏系统导航栏",
                "日志、设置首页、进度与 AI 设置继续使用固定玻璃顶栏，点按图标动效不变",
                "版本号升到 1.4.4 (54)",
            ],
            sections: [
                ReleaseSection(kind: .fixed, items: [
                    "1.4.3 (53) 出现的右滑返回失效修复，二级页回到原生导航。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "右滑返回效果待真机确认。",
                ]),
            ]),
        BuildRelease(
            build: 53, date: "2026-12-25", commit: "c7a1da1",
            notes: [
                "图标重塑 · 形神兼备",
                "实时活动启用 Apple 小 iPhone 轮廓，自动静音与旧版主页同步改用官方造型",
                "分部件动画节奏保持，界面布局与帧率不变",
                "版本号升到 1.4.3 (53)",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "gauge.with.needle、number.circle、iphone.gen3、speaker.slash.fill、house.fill 等图标完成重绘。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "图标观感尚未收到真机反馈；右滑返回失效已在 1.4.4 (54) 修复。",
                ]),
            ]),
        BuildRelease(
            build: 52, date: "2026-12-25", commit: "06fed72",
            notes: [
                "顶栏重写 · 轻巧随行",
                "页面切换时顶栏固定，不再弹出或淡入",
                "点按只让图标运动，玻璃按钮与胶囊留在原位",
                "版本号升到 1.4.2 (52)",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "声明式顶栏落地，交互层次更干净。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "双层玻璃已解决，图标点按弹性待真机确认；后续调整见 1.4.3 (53)。",
                ]),
            ]),
        BuildRelease(
            build: 51, date: "2026-12-25", commit: "c1ad9a3",
            notes: [
                "单层玻璃 · 点按有度",
                "顶栏按钮点按先弹后切页、分享或清空确认",
                "顶栏按钮与日志搜索条随页面入场，日志页补齐动效",
                "版本号升到 1.4.1 (51)",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "顶栏玻璃层级与点按反馈统一。",
                ]),
            ]),
        BuildRelease(
            build: 50, date: "2026-12-25", commit: "415d637",
            notes: [
                "悬浮顶栏 · 交互有序",
                "顶栏按钮点按回弹，首页、分享、刷新、清空各自动作",
                "日志搜索升级同风格玻璃搜索条，筛选与分享导出延续",
                "版本号升到 1.4 (50)",
            ],
            sections: [
                ReleaseSection(kind: .added, items: [
                    "统一悬浮玻璃顶栏设计语言，点按动效分控件编排。",
                ]),
            ]),
        BuildRelease(
            build: 49, date: "2026-12-24", commit: "bebbeeb",
            notes: [
                "暗色退后 · 图形先行",
                "无底色图标取消额外提亮，颜色回归主题本色",
                "版本号升到 1.3.2 (49)，补全 1.3.1 (48) 真机已知问题",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "深色模式图标底色后退，辨识度优先。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "深色图标观感尚未真机确认。",
                ]),
            ]),
        BuildRelease(
            build: 48, date: "2026-12-24", commit: "4906b21",
            notes: [
                "深色适配 · 全量点亮",
                "深色模式应用图标改为透明背景，系统可正常切换深色版本",
                "版本号升到 1.3.1 (48)，补全 1.3 (47) 真机已知问题",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "全应用图标完成深色适配，应用图标支持系统深色切换。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "深色图标观感待真机确认；重签名场景的深色变体需核对签名配置，后续修复见 1.3.2 (49)。",
                ]),
            ]),
        BuildRelease(
            build: 47, date: "2026-12-24", commit: "2f1c9f5",
            notes: [
                "表达焕新 · 触发有序",
                "版本更新历史从摘要到详细记录全面重写，信息完整保留",
                "设置页图标改为显式进入令牌触发：进入重置，滚入屏幕才播放",
                "版本号升到 1.3 (47)，补全 1.3 (46) 已知问题",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "文案、更新历史与设置图标触发机制同步整理。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "深色图标与主屏应用图标观感待真机确认，后续修复见 1.3.1 (48)。",
                ]),
            ]),
        BuildRelease(
            build: 46, date: "2026-12-24", commit: "1861253",
            notes: [
                "触感分层 · 日出新生",
                "AI 设置分组收起再展开，图标重新播放",
                "欢迎页方块小房子替换为日出，打开时太阳缓缓升起",
                "按键、开关、保存、删除加入分级触感反馈，手感贴近 Telegram",
            ],
            sections: [
                ReleaseSection(kind: .added, items: [
                    "分级触感反馈上线：选择、轻触、中等、重触与成功、错误、警告分层呈现。",
                ]),
                ReleaseSection(kind: .improved, items: [
                    "AI 设置展开令牌触发重播；日出图标替换方块造型；旧已知问题回填真机结论（已在真机使用）。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "图标观感与后续版本衔接见 1.3 (47)。",
                ]),
            ]),
        BuildRelease(
            build: 45, date: "2026-12-24", commit: "49d5d0d",
            notes: [
                "原生导航 · 双图过渡",
                "新增两个启动开关：进入应用时显示欢迎页、显示「欢迎回来」提示",
                "「欢迎回来」提示依赖欢迎页，欢迎页关闭时置灰并同步关闭",
                "新增原生菜单与页面仅使用 iOS 26+ SDK",
                "版本号升到 1.3 Beta (45)",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "学习总览原生导航与双图层淡入淡出落地，启动欢迎选项补齐。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "欢迎页与双图层过渡待真机确认，后续结论见 1.3 (46)。",
                ]),
            ]),
        BuildRelease(
            build: 44, date: "2026-12-24", commit: "0b3e3b4",
            notes: [
                "分段切换 · 图标归位",
                "AI 设置整页图标去重，模型列表按行轮换颜色",
                "AI 设置分组每次展开重新播放图标动效",
                "关于页作者署名改为 wenrouyaya",
                "版本号升到 1.3 Beta (44)",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "学习总览过渡、AI 设置图标与作者署名整理。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "学习总览过渡待真机确认，后续结论见 1.3 Beta (45)。",
                ]),
            ]),
        BuildRelease(
            build: 43, date: "2026-12-24", commit: "3624e0b",
            notes: [
                "逐帧过渡 · 图标成组",
                "底栏设置齿轮升级三辐内轮与 12 个圆润柔齿造型",
                "AI 设置每个分区与每一行补齐同款动画图标",
                "版本号升到 1.3 Beta (43)",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "学习总览 120 Hz 逐帧过渡、齿轮造型与 AI 设置图标统一。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "学习总览逐帧过渡待真机确认，后续结论见 1.3 Beta (44)。",
                ]),
            ]),
        BuildRelease(
            build: 42, date: "2026-12-24", commit: "fae77e0",
            notes: [
                "过渡补齐 · 挥手成形",
                "「回到前台时显示欢迎」升级挥手剪影，动作自然回弹",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "学习总览过渡与挥手剪影落地，与既有图标共用动画管线。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "学习总览过渡已在真机复测；后续精修见 1.3 Beta (45)。",
                ]),
            ]),
        BuildRelease(
            build: 41, date: "2026-12-24", commit: "a0cf858",
            notes: [
                "交卷有序 · 提示有度",
                "其他任务点识别题目先提示，手动识别完成可直接提交",
                "学习总览切换更顺，底栏随课程网页上滑自动收起",
                "「回到前台时显示欢迎」升级挥手图标，新提示统一原生弹入",
                "版本号升到 1.3 Beta (41)",
            ],
            sections: [
                ReleaseSection(kind: .added, items: [
                    "考试自动交卷、整卷预览与逐题模式上线；其他任务点识别提示与手动识别提交补齐。",
                ]),
                ReleaseSection(kind: .improved, items: [
                    "学习总览错开入场、课程网页上滑收纳底栏、挥手图标与原生弹入统一。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "系统原生底栏、不抢点击的手势与挥手轮廓已在真机实测；后续衔接见 1.3 Beta (42)、1.3 Beta (43)、1.3 Beta (45)。",
                ]),
            ]),
        BuildRelease(
            build: 40, date: "2026-12-24", commit: "ffec4ab",
            notes: [
                "齿轮新生 · 星点迸发",
                "AI 设置图标升级魔法棒，挥动后迸出星点",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "设置与 AI 设置入口图标重塑，分部件动作节奏统一。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "齿轮与魔法棒已在真机实测；后续衔接见 1.3 Beta (43)。",
                ]),
            ]),
        BuildRelease(
            build: 39, date: "2026-12-24", commit: "98d88a2",
            notes: [
                "高频底栏 · 折叠分组",
                "设置齿轮与 AI 星星动画重做，节奏干脆",
                "「提交前复核」更名为「是否询问我提交」，默认开启",
                "AI 设置改为分组折叠，定位更高效",
                "实验：其他任务点里的题也作答",
                "版本号升到 1.3 Beta (39)",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "底栏图标 80 毫秒起播、120 Hz 预绘制；折叠分组与减弱动态效果保持。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "底栏图标已在真机实测；其他任务点实验尚未上真机。",
                ]),
            ]),
        BuildRelease(
            build: 38, date: "2026-12-24", commit: "cc8c20c",
            notes: [
                "原生底栏 · 灵动加持",
                "刷新、历史等箭头图标与小 iPhone 重新描线",
                "同步上游 v2.6.1：考试修复、PR #78、issue #77、题号 1 重复、错误域名与注入脚本修正",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "系统原生底栏 + 灵动底栏图标；箭头、小 iPhone、齿轮造型统一；减弱动态效果与回到课程封面逻辑保持。",
                ]),
                ReleaseSection(kind: .upstream, items: [
                    "同步上游 v2.6.1 的考试修复、PR #78 与 issue #77：题号 1 重复、错误域名与注入脚本问题一并收敛。",
                ], heading: "同步上游 v2.6.1"),
                ReleaseSection(kind: .known, items: [
                    "系统原生底栏已在真机实测。",
                ]),
            ]),
        BuildRelease(
            build: 37, date: "2026-12-23", commit: "b123332",
            notes: [
                "液态底栏 · 点按有灵",
                "液态玻璃、果冻回弹与镜片效果统一；齿轮转动一整圈",
                "再次轻点「课程」回到课程封面；滑动收纳底栏、减弱动态效果、舒缓动画节奏可独立控制",
                "保留系统原生底栏回退，版本号升到 1.3 Beta (37)",
            ],
            sections: [
                ReleaseSection(kind: .added, items: [
                    "Telegram 式液态玻璃底栏上线，点按动效与收纳行为统一；可回退系统原生底栏。",
                ]),
            ]),
        BuildRelease(
            build: 36, date: "2026-12-23", commit: "b123332",
            notes: [
                "手势圆润 · 图标归真",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "免责声明入口图标轮廓柔化，与分部件动画体系一致。",
                ]),
            ]),
        BuildRelease(
            build: 35, date: "2026-12-23", commit: "d2af694",
            notes: [
                "分部件动效 · 全程随行",
                "实时活动随任务真实结束状态收束",
                "修复后台中断提示不出现；恢复设置页文字模糊等动画",
                "动画节奏整体放缓；实时活动新增视频实时进度",
                "新增「混音播放（实验）」开关",
                "版本号升到 1.2 (35)",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "分部件图标体系扩展；实时活动跟随结束状态；视频实时进度与混音播放实验上线。",
                ]),
            ]),
        BuildRelease(
            build: 34, date: "2026-12-22", commit: "4cbc474",
            notes: [
                "可见即播 · 暂停有提示",
                "后台被暂停时实时活动提示回到前台继续：显示「已暂停」并保留已答题数，不发通知",
                "全量动画图标核对完成，统一遵守「可见才播放」规则",
            ],
            sections: [
                ReleaseSection(kind: .fixed, items: [
                    "设置二级页图标触发、后台中断提示可见性修复。",
                ]),
            ]),
        BuildRelease(
            build: 33, date: "2026-12-22", commit: "a2976f6",
            notes: [
                "按题计数 · 分部落位",
                "图标动画幅度更大、节奏更舒缓；设置首页与动画页启用分部件图标",
                "课程封面图标补齐动画",
                "修复图标进入页面即全部播完：仅播放滚入屏幕的图标",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "分部件图标扩面，实时题号按真实填写计数。",
                ]),
                ReleaseSection(kind: .fixed, items: [
                    "图标可见性触发修正，离屏不预载。",
                ]),
            ]),
        BuildRelease(
            build: 32, date: "2026-12-22", commit: "fd3eb0d",
            notes: [
                "稳定为先 · 计数归真",
                "修复设置项点按无响应：图标不再拦截点按",
                "实时题号改为统计真实填入页面的题：「已答 n 题 · 还差 m 题」，从 0 开始",
            ],
            sections: [
                ReleaseSection(kind: .fixed, items: [
                    "iOS 27 图标动画闪退与点按拦截修复；历史静态图不再使用系统符号动画。",
                ]),
            ]),
        BuildRelease(
            build: 31, date: "2026-12-22", commit: "11f00b7",
            notes: [
                "版本成型 · 原生进阶",
                "设置升级二级分组页，长文页滚动不再掉帧；动画页新增「全部动画」总开关",
                "设置、关于、使用说明图标各有动作，滚动到屏幕上才播一次",
                "作答时灵动岛与锁屏显示实时题号；学习总览迁入「进度」页",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "1.2 Beta (27)–(30) 全量交付；二级页、全部动画、图标动效、实时题号与进度页学习总览落位。",
                ]),
            ]),
        BuildRelease(
            build: 30, date: "2026-12-22", commit: "144c359",
            notes: [
                "静默完成 · 分层可控",
                "实时活动显示视频进度与分阶段图标，锁屏卡片更紧凑；刷新或回主页后封面不再停在已取消",
                "页面动效分层可控：逐字标题、弹性滚动、液态玻璃运行按钮、完成庆祝均可单独关闭",
                "新增开关：本地答案缓存（默认开）、学习总览（默认关）、回到前台时显示欢迎",
            ],
            sections: [
                ReleaseSection(kind: .added, items: [
                    "本地答案缓存、学习总览与回到前台欢迎上线；实时活动静默完成。",
                ]),
                ReleaseSection(kind: .improved, items: [
                    "动效开关、实时活动与封面状态收束。",
                ]),
            ]),
        BuildRelease(
            build: 29, date: "2026-12-21", commit: "9cdac2c",
            notes: [
                "格式精准 · 细节收尾",
                "空闲时再点「课程」回到封面；底栏下滑自动收起，可在设置关闭",
                "新增「无任务点标记的测验也作答」（默认关）；视频停在最后一秒自动收尾一次",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "图片格式识别、封面返回、底栏收纳与视频收尾补齐。",
                ]),
            ]),
        BuildRelease(
            build: 28, date: "2026-12-21", commit: "b63f390",
            notes: [
                "说明分层 · 欢迎常新",
                "新增「使用说明」：设置 › 关于 › 使用说明，按主题展开",
                "欢迎语更丰富，每次随机出现且不连续重复",
            ],
            sections: [
                ReleaseSection(kind: .added, items: [
                    "使用说明页上线，说明分层承载。",
                ]),
                ReleaseSection(kind: .improved, items: [
                    "设置说明与欢迎语体验整理。",
                ]),
            ]),
        BuildRelease(
            build: 27, date: "2026-12-21", commit: "8887b04",
            notes: [
                "网页答题 · 实验上线",
                "在 AI 设置 › 答题方式启用，登录一次 DeepSeek 网页后，章节测验与作业文字题可发送",
                "异常仅跳过当前批次并提示，可一键切回 API；考试始终走 API",
            ],
            sections: [
                ReleaseSection(kind: .added, items: [
                    "DeepSeek 网页版答题上线，实验性开关默认关闭。",
                ]),
            ]),
        BuildRelease(
            build: 26, date: "2026-12-21", commit: "9810f1c",
            notes: [
                "自动回帖 · 提交前复核",
                "作业全部作答后自动提交，可先弹复核页确认",
                "图标与文字对齐，关于页图标不再压标题",
                "AI 确认弹窗采用系统式轻弹",
            ],
            sections: [
                ReleaseSection(kind: .added, items: [
                    "讨论自动回帖、作业自动提交与提交前复核上线。",
                ]),
                ReleaseSection(kind: .improved, items: [
                    "排版与弹窗质感统一。",
                ]),
            ]),
        BuildRelease(
            build: 25, date: "2026-12-21", commit: "6fb4a8e",
            notes: [
                "上游同步 · 权益先行",
                "首次打开需读完免责声明，读满 3 秒才可同意",
                "运行结束仅发一条通知，完成、出错、卡住清晰可辨",
                "确认弹窗升级液态玻璃，被裁切网页恢复滚动",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "上游 2.6.0 能力同步，首次启动免责声明与运行通知整理。",
                ]),
            ]),
        BuildRelease(
            build: 24, date: "2026-12-20", commit: "3a291f2",
            notes: [
                "免责声明 · 隐私成章",
                "分为免责声明、隐私与数据安全、其他三部分",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "免责声明结构完整化，隐私说明独立成章。",
                ]),
            ]),
        BuildRelease(
            build: 23, date: "2026-12-20", commit: "29b4918",
            notes: [
                "隐私承诺 · 数据自知",
                "明确不存密码、不收集个人信息",
            ],
            sections: [
                ReleaseSection(kind: .added, items: [
                    "免责声明入口与隐私承诺上线。",
                ]),
            ]),
        BuildRelease(
            build: 22, date: "2026-12-20", commit: "0a3aada",
            notes: [
                "流光背景 · 封面升级",
                "浅色模式整体压暗，降低刺眼感",
                "课程封面可查看运行状态与进度",
                "封面上的首页、刷新按钮点按直达网页",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "背景流光、浅色配色与课程封面信息升级。",
                ]),
                ReleaseSection(kind: .fixed, items: [
                    "设置项点按无响应原因修正：图标不再拦截点按。",
                ]),
            ]),
        BuildRelease(
            build: 21, date: "2026-12-20", commit: "6eab342",
            notes: [
                "跟手滑块 · 柔和配色",
                "等待时间滚轮加入分隔线与轻震",
                "配色更柔和，深浅双套，背景缓缓流动",
                "全页面统一模糊渐入",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "动效、配色与触感细节统一。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "设置项点按无响应，已在 1.0 (22) 修复。",
                ]),
            ]),
        BuildRelease(
            build: 20, date: "2026-12-20", commit: "c003c0f",
            notes: [
                "卡死修复 · 记录升级",
                "文字颜色跟随系统深浅色，配色仅在变化时计算",
                "等待时间回归系统滚轮，倍速仅使用系统滑块",
                "版本更新历史升级为详细记录",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "更新历史详细记录上线。",
                ]),
                ReleaseSection(kind: .fixed, items: [
                    "卡死原因定位与修复，配色计算收敛。",
                ]),
            ]),
        BuildRelease(
            build: 19, date: "2026-12-20", commit: "5d203aa",
            notes: [
                "配色新生 · 历史独立",
                "视频倍速使用系统滑块，等待时间滚轮加入分隔线",
                "欢迎语更生活化，每句带表情",
                "更新记录新增独立「版本更新历史」",
            ],
            sections: [
                ReleaseSection(kind: .added, items: [
                    "配色系统与版本更新历史页面上线。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "点「进去看看」后卡死，已在 1.0 (20) 修复。",
                ]),
            ]),
        BuildRelease(
            build: 18, date: "2026-12-20", commit: "324ceac",
            notes: [
                "课程封面 · 八套主题",
                "AI 运行时刷新、回主页、前进后退前先询问",
                "8 套背景配色，按钮与进度条同步变色",
                "删除、清除类操作每次先确认",
            ],
            sections: [
                ReleaseSection(kind: .added, items: [
                    "课程封面与背景配色体系上线。",
                ]),
            ]),
        BuildRelease(
            build: 17, date: "2026-12-20", commit: "d951856",
            notes: [
                "过渡顺滑 · 首个稳定版",
                "倍速与等待时间改为滚轮，无需弹出键盘",
                "「今日学习」直接显示当日数字",
                "首个可放心使用的 1.0 版本",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "过渡、输入与今日学习信息整理。",
                ]),
            ]),
        BuildRelease(
            build: 16, date: "2026-12-20", commit: "62bc5d1",
            notes: [
                "欢迎居中 · 滑块输入",
                "时钟首次出现从模糊浮现，切换不闪白",
                "倍速与等待时间改为滑块",
                "实验功能统一标注「实验性」",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "欢迎页视觉与设置交互整理。",
                ]),
            ]),
        BuildRelease(
            build: 15, date: "2026-12-19", commit: "656b43d",
            notes: [
                "欢迎页焕新 · 工具栏回归",
                "时钟从模糊浮现，并轻微移动防烧屏",
                "「课程」工具栏按钮回归",
            ],
            sections: [
                ReleaseSection(kind: .added, items: [
                    "欢迎页视觉系统上线。",
                ]),
            ]),
        BuildRelease(
            build: 14, date: "2026-12-19", commit: "c56c11a",
            notes: [
                "闪退修复 · 稳定回归",
                "修复点「课程」网页闪退",
                "课程网页部分回退 1.0 (7) 稳定方案",
            ],
            sections: [
                ReleaseSection(kind: .fixed, items: [
                    "启动闪退与课程网页闪退修复，网页方案回退稳定基线。",
                ]),
            ]),
        BuildRelease(
            build: 13, date: "2026-12-19", commit: "e18a71b",
            notes: [
                "网页闪退 · 尝试修复",
                "调整深色模式应用图标",
            ],
            sections: [
                ReleaseSection(kind: .fixed, items: [
                    "课程网页闪退尝试修复。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "点「课程」网页闪退未彻底解决，已在 1.0 (14) 修复。",
                ]),
            ]),
        BuildRelease(
            build: 12, date: "2026-12-19", commit: "9066ca6",
            notes: [
                "动效提速 · 图标多态",
                "新增「动画速度」与「背景配色」",
                "设置行对齐修正",
                "应用图标新增深色与着色风格",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "动画速度、背景配色与应用图标风格扩展。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "点「课程」网页闪退问题仍存在，已在 1.0 (14) 修复。",
                ]),
            ]),
        BuildRelease(
            build: 11, date: "2026-12-19", commit: "6af11fa",
            notes: [
                "液态玻璃 · 今日学习",
                "「进度」页新增「今日学习」",
            ],
            sections: [
                ReleaseSection(kind: .added, items: [
                    "液态玻璃视觉与今日学习模块上线。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "点「课程」网页可能闪退，已在 1.0 (14) 修复。",
                ]),
            ]),
        BuildRelease(
            build: 10, date: "2026-12-19", commit: "b96dce4",
            notes: [
                "加载提速 · 逐层浮现",
                "「课程」页提前加载，白屏显著减少",
                "「欢迎回来」开场位置调整",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "加载与入场体验优化。",
                ]),
            ]),
        BuildRelease(
            build: 9, date: "2026-12-19", commit: "741594c",
            notes: [
                "欢迎回来 · 顺滑切换",
                "新增「欢迎回来」开场",
                "欢迎页按锁屏风格重新排版",
                "内容逐行浮现",
            ],
            sections: [
                ReleaseSection(kind: .added, items: [
                    "欢迎回来开场上线。",
                ]),
                ReleaseSection(kind: .improved, items: [
                    "欢迎页与切页顺滑度提升。",
                ]),
            ]),
        BuildRelease(
            build: 8, date: "2026-12-19", commit: "cf2df8c",
            notes: [
                "欢迎页首发 · 玻璃工作区",
                "工作区升级液态玻璃风格",
                "刷新与中断加载拆分双按钮",
                "修复首次加载显示异常",
            ],
            sections: [
                ReleaseSection(kind: .added, items: [
                    "欢迎页与液态玻璃工作区上线。",
                ]),
                ReleaseSection(kind: .fixed, items: [
                    "首次加载显示修正。",
                ]),
            ]),
        BuildRelease(
            build: 7, date: "2026-12-19", commit: "47577bc",
            notes: [
                "章节同步 · 进度校准",
                "「进度」页章节显示更准确",
            ],
            sections: [
                ReleaseSection(kind: .fixed, items: [
                    "章节同步与进度显示修正。",
                ]),
            ]),
        BuildRelease(
            build: 6, date: "2026-12-19", commit: "e917009",
            notes: [
                "后台保活 · 心跳可见",
                "「日志」新增「保活」分类",
            ],
            sections: [
                ReleaseSection(kind: .added, items: [
                    "网页后台保活上线，保活日志分类补齐。",
                ]),
                ReleaseSection(kind: .known, items: [
                    "iOS 不保证持续后台运行，保活尽力而为。",
                ]),
            ]),
        BuildRelease(
            build: 5, date: "2026-12-18", commit: "b3e57b2",
            notes: [
                "实时活动 · 全场景覆盖",
                "点实时活动仅打开应用",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "实时活动覆盖全运行场景，点击行为收敛。",
                ]),
            ]),
        BuildRelease(
            build: 4, date: "2026-12-18", commit: "95ccd56",
            notes: [
                "灵动岛上线 · 深色修正",
                "深色模式配色修正",
            ],
            sections: [
                ReleaseSection(kind: .added, items: [
                    "灵动岛与锁屏实时活动上线。",
                ]),
                ReleaseSection(kind: .fixed, items: [
                    "深色模式网页底色与确认卡片配色修正。",
                ]),
            ]),
        BuildRelease(
            build: 3, date: "2026-12-18", commit: "8d37792",
            notes: [
                "密钥稳存 · 连接可达",
                "API Key 自动保存",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "API Key 自动保存机制落地。",
                ]),
                ReleaseSection(kind: .fixed, items: [
                    "认证失败修复，钥匙串不可用时回落本机文件。",
                ]),
            ]),
        BuildRelease(
            build: 2, date: "2026-12-18", commit: "1c49d3e",
            notes: [
                "脚本同步 · 账号有序",
                "新账号自动命名「账号 N」",
                "删除账号前确认",
            ],
            sections: [
                ReleaseSection(kind: .improved, items: [
                    "脚本同步、账号命名与删除确认。",
                ]),
            ]),
        BuildRelease(
            build: 1, date: "2026-12-18", commit: "563ecb5",
            notes: [
                "iOS 首发 · 原生起点",
                "多账号独立登录",
                "AI 答题：作业、考试、章节测验",
            ],
            sections: [
                ReleaseSection(kind: .added, items: [
                    "iOS 原生客户端首发，多账号与 AI 答题基础能力上线。",
                ]),
            ]),
    ]
}
