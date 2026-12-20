import Foundation

/// Build 19: every iOS build, newest first, for 设置 → 关于 → 版本更新历史 (and 「本次更新」 = the first
/// entry). User-facing Simplified Chinese; builds before 1.0 are 2.5.12 (n), 17+ 正式版 1.0 (n).
/// Pure data, unit-tested (order, versions, 2–6 lines each).
struct BuildRelease: Equatable {
    let build: Int
    /// Local date (Asia/Shanghai calendar day) the build was made, yyyy-MM-dd.
    let date: String
    let notes: [String]

    var version: String { build >= ReleaseHistory.firstReleaseBuild ? "1.0" : "2.5.12" }

    var title: String {
        build >= ReleaseHistory.firstReleaseBuild ? "正式版 1.0 (\(build))" : "2.5.12 (\(build))"
    }

    /// 「2026年12月20日」
    var dateText: String {
        let parts = date.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return date }
        return "\(parts[0])年\(parts[1])月\(parts[2])日"
    }
}

enum ReleaseHistory {
    /// First build released as 正式版 1.0.
    static let firstReleaseBuild = 17

    static var current: BuildRelease { all[0] }

    static let all: [BuildRelease] = [
        BuildRelease(build: 19, date: "2026-12-20", notes: [
            "全新 20 套壁纸风格配色，含纯白、纯黑，还能自定义",
            "视频倍速改用系统滑块，等待时间滚轮加了分隔线",
            "欢迎语更接地气，每句都带表情，只聊生活不聊学习",
            "背景配色收进一行，更新记录单独放进「版本更新历史」",
        ]),
        BuildRelease(build: 18, date: "2026-12-20", notes: [
            "新的「课程」封面：上次停在哪、今天的统计和快捷按钮",
            "AI 运行中刷新网页、回主页或前进后退前会先问你",
            "8 套背景配色，按钮和进度条跟着变色，还能每日轮换",
            "更多欢迎语：按时段、周末、考试季和今天的进度变化",
            "删除、清除类操作每次都先确认",
            "新增「关于」页，说明文字全面更新",
        ]),
        BuildRelease(build: 17, date: "2026-12-20", notes: [
            "欢迎页进入工作区的过渡更顺滑，不再跳动",
            "倍速和等待时间改用滚轮选择，不用再弹键盘",
            "「今日学习」直接显示当天的数字",
            "改名为正式版 1.0",
        ]),
        BuildRelease(build: 16, date: "2026-12-20", notes: [
            "欢迎页改成居中排版，时钟更柔和",
            "修好时钟第一次出现时发糊和切换时的白闪",
            "倍速和等待时间改用滑块，等待时间可选 0–10 秒",
            "实验性功能标上「（实验性）」",
        ]),
        BuildRelease(build: 15, date: "2026-12-19", notes: [
            "全新欢迎页：大时钟、日期和两行欢迎语",
            "时钟从模糊中浮现，还会轻微移动防止烧屏",
            "「课程」工具栏按钮回来了",
        ]),
        BuildRelease(build: 14, date: "2026-12-19", notes: [
            "修复打开应用时闪退",
            "修复点「课程」网页时闪退",
            "稳定性修复",
        ]),
        BuildRelease(build: 13, date: "2026-12-19", notes: [
            "稳定性修复",
            "深色模式应用图标调整",
        ]),
        BuildRelease(build: 12, date: "2026-12-19", notes: [
            "切换页面和开场动画更干净顺滑",
            "新增「动画速度」和「背景配色」",
            "设置里各行对齐更整齐",
            "新增深色和着色风格的应用图标",
            "稳定性修复",
        ]),
        BuildRelease(build: 11, date: "2026-12-19", notes: [
            "只支持 iOS 26，所有页面统一为液态玻璃风格",
            "「进度」页新增「今日学习」",
            "稳定性修复",
        ]),
        BuildRelease(build: 10, date: "2026-12-19", notes: [
            "卡片和背景一起依次浮现",
            "「课程」页提前加载，减少白屏",
            "「欢迎回来」开场位置调整",
        ]),
        BuildRelease(build: 9, date: "2026-12-19", notes: [
            "切换页面更流畅，不再卡顿",
            "新增「欢迎回来」开场",
            "欢迎页参照锁屏样式重新排版",
            "每一行内容依次浮现",
        ]),
        BuildRelease(build: 8, date: "2026-12-19", notes: [
            "新增欢迎页：时钟、欢迎语和今天的学习小结",
            "液态玻璃风格的工作区",
            "键盘上新增「完成」，刷新和中断加载分成两个按钮",
            "修复第一次加载的问题",
        ]),
        BuildRelease(build: 7, date: "2026-12-19", notes: [
            "灵动岛里的章节跟着网页更新，不再停在旧章节",
            "「进度」页的章节显示更准确",
        ]),
        BuildRelease(build: 6, date: "2026-12-19", notes: [
            "新增网页后台保活（实验性），尽量让课程在后台继续",
            "「日志」新增「保活」分类，方便查看后台有没有被暂停",
        ]),
        BuildRelease(build: 5, date: "2026-12-18", notes: [
            "课程、作业和考试运行时都会显示实时活动",
            "点实时活动只会打开应用，不会跳到别的页面",
        ]),
        BuildRelease(build: 4, date: "2026-12-18", notes: [
            "新增灵动岛和锁屏实时活动，显示 AI 答题进度",
            "深色模式配色修复",
        ]),
        BuildRelease(build: 3, date: "2026-12-18", notes: [
            "修复 API Key 有时保存不上、测试连接失败",
            "API Key 自动保存",
            "没填 API Key 时给出明确提示",
        ]),
        BuildRelease(build: 2, date: "2026-12-18", notes: [
            "与桌面版最新的答题和课程脚本同步",
            "新账号自动命名为「账号 N」",
            "删除账号前先确认",
        ]),
        BuildRelease(build: 1, date: "2026-12-18", notes: [
            "第一个 iOS 版本：原生界面 + 学习通网页",
            "多账号，各自独立登录",
            "AI 答题：作业、考试和章节测验",
            "课程视频在页面内播放，不会全屏",
        ]),
    ]
}
