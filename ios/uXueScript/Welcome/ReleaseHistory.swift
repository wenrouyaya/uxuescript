import Foundation

/// Every iOS build, newest first, for 设置 → 关于 → 版本更新历史 (and 「本次更新」 = the first entry's
/// `notes`). Build 20: a detailed record per build for diagnosing problems — date, commit, and grouped
/// items 新增 / 改进 / 修复 / 已知问题 (incl. builds that were unusable, what broke and where it was fixed).
/// Generated from the same source as CHANGELOG.md. Builds before 1.0 are 2.5.12 (n), 17+ 正式版 1.0 (n).
/// Pure data, unit-tested (every build 1…24 present, order, dates, commits, sections).
enum ReleaseSectionKind: String, CaseIterable {
    case added, improved, fixed, known

    var title: String {
        switch self {
        case .added: return "新增"
        case .improved: return "改进"
        case .fixed: return "修复"
        case .known: return "已知问题"
        }
    }
}

struct ReleaseSection: Equatable {
    let kind: ReleaseSectionKind
    let items: [String]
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

    func items(_ kind: ReleaseSectionKind) -> [String] {
        sections.first { $0.kind == kind }?.items ?? []
    }
}

enum ReleaseHistory {
    /// First build released as 正式版 1.0.
    static let firstReleaseBuild = 17

    static var current: BuildRelease { all[0] }

    static let all: [BuildRelease] = [
        BuildRelease(build: 24, date: "2026-12-20", commit: "8c4655d", notes: [
            "免责声明更新为完整的《免责声明与隐私政策》",
            "分为免责声明、隐私与数据安全、其他三部分",
        ], sections: [
            ReleaseSection(kind: .improved, items: [
                "设置 › 关于 › 「免责声明」：页面内容换成完整的《免责声明与隐私政策》——开头说明，然后是「一、免责声明」（非官方性质与权属、风险告知、用途限制与合规义务、「现状」提供与 AI 准确性、责任限制、开源许可与二次分发、未成年人）、「二、隐私与数据安全」（不收集不上传、本地存储、第三方 AI 服务）和「三、其他」（条款更新、可分割性）。每一部分是一张卡片，小标题加正文，文字可以选中复制。原来的 6 行简短说明已删除。",
            ]),
        ]),
        BuildRelease(build: 23, date: "2026-12-20", commit: "29b4918", notes: [
            "关于新增「免责声明」",
            "说明隐私与数据：不保存账号密码、不收集个人信息",
        ], sections: [
            ReleaseSection(kind: .added, items: [
                "设置 › 关于 › 「免责声明」：新页面「免责声明与隐私」，说明本应用不保存学习通账号密码（只在本机保留登录状态）、AI 的 API Key 只存在本机钥匙串、不收集不上传个人信息也没有统计追踪、题目只发给你自己选的 AI 服务商、本应用是与超星和学习通无关的非官方工具，以及 AI 答案可能有误需自行核对、后果由使用者自行承担。",
            ]),
        ]),
        BuildRelease(build: 22, date: "2026-12-20", commit: "0a3aada", notes: [
            "背景流动更明显：色块缓缓漂移、颜色慢慢变换（流光）",
            "浅色模式背景整体调暗，不再刺眼",
            "课程封面显示运行状态与当前进度",
            "封面上的首页/刷新按钮直接进入网页",
        ], sections: [
            ReleaseSection(kind: .added, items: [
                "课程封面显示运行状态与当前进度：脚本运行时，封面顶部显示「运行中」（绿点轻轻闪动）、「已暂停」（网页在等你确认）、「已完成」或「出错了」，下面是当前课程和章节、正在做的任务类型（视频、文档、章节测验等，作业和考试显示答题进度）、「第 3/12 节」和进度条，以及本次已运行的时间。内容全部来自应用已有的状态（和进度页、灵动岛一样），不会额外访问学习通，也不会向网页注入任何东西。没有在运行时封面保持原样。",
                "封面上的「学习通首页」「刷新网页」执行后直接进入网页，和「进入课程」一样；运行中仍会先问「AI 正在运行」，选取消就留在封面。",
            ]),
            ReleaseSection(kind: .improved, items: [
                "背景流动明显多了，像系统的极光动态壁纸：色块在屏幕上来回漂移约屏幕的 13–18%，每个点 14–22 秒一个来回、彼此错开；同时每块颜色和相邻颜色之间慢慢过渡（约 15%），形成流光。仍然最多每秒 30 帧，在课程网页、后台、低电量模式、系统「减弱动态效果」、欢迎区与工作区切换时以及关闭「背景流动」后暂停。",
                "浅色模式背景整体调暗：色块亮度降到柔和的中浅色（不再接近白色），中心也不再有发白的亮点；颜色变换时也不会变得更亮。几块颜色之间拉开了深浅层次，流动起来更容易看出来。文字和按钮颜色对比度全部重新检查通过。深色模式不变。",
            ]),
            ReleaseSection(kind: .fixed, items: [
                "1.0 (21) 背景几乎看不出在动的原因：漂移幅度只有屏幕的 4.5%、一个来回要 26–40 秒，加上浅色配色彼此非常接近，肉眼基本察觉不到。检查了暂停条件（设置默认开启、旧设置读取、切换动画后的恢复、前后台），没有发现会一直卡在暂停的情况。",
                "背景流动暂停后再继续时从原来的位置接着动，不会跳回起点；切换标签页再回来、欢迎区和工作区来回切换时背景不再跳一下。",
                "欢迎区与工作区快速来回切换时，只有最后一次切换结束才恢复流动；回到前台时清除残留的暂停，避免背景停住不动。",
            ]),
            ReleaseSection(kind: .known, items: [
                "视频播放进度百分比目前不在封面上显示：应用里没有现成的数据，为了不额外读取网页，这次没有加。",
                "纯白配色在浅色模式下仍是纯白（这是它本来的样子）；觉得刺眼可以换成其他浅色配色。",
                "新的流动效果和调暗后的浅色配色尚未在真机上确认观感和耗电。",
            ]),
        ]),
        BuildRelease(build: 21, date: "2026-12-20", commit: "6eab342", notes: [
            "倍速滑条改为顺滑拖动、松手轻柔吸附，去掉多余震动",
            "等待时间滚轮加分隔线与逐格震动",
            "主题配色调柔和、深浅色各自适配、背景流光流动（可关）",
            "所有页面统一模糊渐入动画",
        ], sections: [
            ReleaseSection(kind: .added, items: [
                "24 套柔和配色：浅色柔和 17 套（棉花糖、蜜桃雪葩、薄荷薰衣草、柠檬晴空、海玻璃、奶油腮红、粉雾花瓣、晴日草地、春日果园、序曲、奶茶、亚麻、雪薄荷、雾紫、婴儿蓝、暖砂、晚霞）和深色 7 套（极光、北极光、午夜蓝、暮色、余烬、深海、紫夜），另有纯白、纯黑、随时间、每日轮换和自定义。",
                "每套配色自动有浅色和深色两个版本：浅色模式是低饱和的柔和浅色，深色模式换成深色底加调暗的色块；不再靠一层灰白薄纱压亮度。",
                "背景流光流动：当前页面的背景缓缓流动（约 25–40 秒一个来回，幅度很小）；设置 › 欢迎区与外观 › 「背景流动」可关闭。切到课程网页、应用退到后台、低电量模式、系统「减弱动态效果」以及欢迎页与工作区切换时自动暂停。",
                "关于、版本更新历史、课程封面和封面里的倍速面板也有了与其他页面相同的模糊渐入动画；分组标题和说明文字从模糊中浮现。构建检查会确认每个原生页面都带这个动画（课程网页除外）。",
            ]),
            ReleaseSection(kind: .improved, items: [
                "视频倍速滑条（设置和课程封面）改为连续拖动：滑块跟手移动，经过一档时轻震一次，松手后轻柔地吸附到最近的一档；拖到两端不再反复震动。",
                "等待时间滚轮：选中框上下各加一条细分隔线；数值变化时轻震一下。",
                "原来偏艳的配色（西瓜、霓虹赛博、青柠、蜜桃汽水、日落、电光暮色、紫罗兰日落、钴蓝、金玫瑰、海洋微风、丝绸渐变、海湾）已换成柔和版本或合并到最接近的新配色，之前的选择会自动迁移。",
                "纯白、纯黑标明适用的模式：纯白在深色模式、纯黑在浅色模式下显示系统默认的分组背景色。",
            ]),
            ReleaseSection(kind: .known, items: [
                "等待时间滚轮是系统滚轮，滚动过程中数值只在某一行停到选中框时才更新，所以震动在每次停下时触发，而不是滚过每一格都震。",
                "背景流动、新配色和新的入场动画尚未在真机上确认观感和耗电；模拟器上未测 CPU 占用。",
                "系统滑块在两端是否还有自带的轻震尚未在真机确认。",
                "真机反馈：背景流动几乎看不出来；浅色模式下背景太亮、刺眼。已在 1.0 (22) 改进。",
            ]),
        ]),
        BuildRelease(build: 20, date: "2026-12-20", commit: "c003c0f", notes: [
            "修复：点「进去看看」后应用卡死",
            "文字颜色跟随系统浅色 / 深色模式，配色只在变化时计算一次",
            "等待时间换回系统滚轮，倍速只用系统滑块",
            "版本更新历史改为详细记录",
        ], sections: [
            ReleaseSection(kind: .improved, items: [
                "文字颜色跟随系统的浅色 / 深色模式；背景配色自动加一层薄纱，保证系统文字在任何配色上都看得清。",
                "设置 › 课程 › 等待时间换回系统滚轮选择器（0–10 秒，每 0.5 秒一档，0 为不等待），系统自带震动和选中框；停下 0.4 秒后自动保存。",
                "视频倍速只用系统滑块，去掉了应用自己加的震动（由系统反馈）。",
                "「关于 › 版本更新历史」改为逐版本的详细记录：日期、提交编号，以及新增、改进、修复和已知问题。",
            ]),
            ReleaseSection(kind: .fixed, items: [
                "修复 1.0 (19) 点「进去看看」后应用立刻卡死、约 10 秒后被系统强制退出（系统报告 0x8BADF00D，场景更新看门狗超时，主线程 10 秒内占满）。",
                "原因：1.0 (19) 给「进度」「AI 设置」「设置」「日志」四个标签页的导航栈强制设置了深色 / 浅色外观，页面里又再设一次并让导航栏跟随配色，这些设置还包在每分钟刷新的时间线里。进入工作区、「进度」页第一次显示时，导航控制器和页面反复互相调整安全区，界面每一轮都被重新标记为需要布局，主线程陷入无限布局循环。设备崩溃报告和模拟器复现的调用栈相同（SwiftUI 渲染 → 导航控制器计算内容边距 → 再次请求布局）。",
                "修复：应用里不再在任何地方强制改外观（导航栏、标签页、页面都不改）；配色只在配色设置、系统深浅色或整点变化时计算一次，各页面直接读取结果；构建检查会拦住任何强制外观的写法。",
                "自定义配色在深色模式下，个别强调色可能和卡片对比不足 3:1，现已自动修正。",
            ]),
            ReleaseSection(kind: .known, items: [
                "深色配色在浅色模式下会被薄纱调亮，看起来比 1.0 (19) 浅；想要深色背景请打开系统深色模式。",
                "自定义配色里的「文字颜色」选项已移除（文字跟随系统），之前保存的选择保留但不再起作用。",
                "系统滑块在每档是否自带震动尚未在真机确认。真机反馈：拖动视频倍速滑块时震动过多（拖到两端还会反复震），吸附生硬；等待时间滚轮没有分隔线、滚动时没有震动；部分配色在浅色模式下太亮太艳。已在 1.0 (21) 改进。",
            ]),
        ]),
        BuildRelease(build: 19, date: "2026-12-20", commit: "5d203aa", notes: [
            "全新 20 套壁纸风格配色，含纯白、纯黑，还能自定义",
            "视频倍速改用系统滑块，等待时间滚轮加了分隔线",
            "欢迎语更接地气，每句都带表情",
            "背景配色收进一行，更新记录单独放进「版本更新历史」",
        ], sections: [
            ReleaseSection(kind: .added, items: [
                "20 套壁纸风格网格渐变配色（推荐：极光、日落、海湾、青柠；渐变 14 套；纯色：纯白、纯黑），外加「随时间」「每日轮换」和「自定义」。",
                "自定义配色：2–4 个颜色、文字颜色（自动 / 浅色字 / 深色字）、强调色，带实时预览。",
                "「关于」新增「本次更新」和「版本更新历史」页面。",
            ]),
            ReleaseSection(kind: .improved, items: [
                "视频倍速改用系统滑块（不调整 / 1.0× / 1.5× / 2.0× 四档），每换一档轻震一下。",
                "等待时间改为带分隔线的滚轮，滚动时数值和震动实时跟随，去掉了快捷按钮。",
                "「背景配色」收进一行，点开后按分组显示预览图；同一时间只展开一行。",
                "欢迎语只聊日常生活，每句都带表情，数量翻倍；去掉考试季欢迎语。",
                "配色的可读性由程序计算：自动加一层薄纱保证文字对比度，强调色太浅或太深会自动微调。旧版配色自动换成最接近的新配色。",
            ]),
            ReleaseSection(kind: .known, items: [
                "无法正常使用：点「进去看看」后应用立刻卡死，约 10 秒后被系统强制退出。原因是四个工作区页面的导航栏被强制改外观，导致界面陷入无限布局循环；已在 1.0 (20) 修复。",
            ]),
        ]),
        BuildRelease(build: 18, date: "2026-12-20", commit: "324ceac", notes: [
            "新的「课程」封面：上次停在哪、今天的统计和快捷按钮",
            "AI 运行中刷新网页、回主页或前进后退前会先问你",
            "8 套背景配色，按钮和进度条跟着变色",
            "删除、清除类操作每次都先确认",
        ], sections: [
            ReleaseSection(kind: .added, items: [
                "「课程」封面：显示上次停在的课程和章节、章节进度、今天的统计，以及「进入课程」「学习通首页」「刷新网页」「倍速」按钮；网页在封面后面照常加载。",
                "课程工具栏新增「课程封面」按钮，可以随时回到封面。",
                "8 套背景配色和「每日轮换」，按钮、开关、进度条跟着配色变色（课程网页和标签栏不变色）。",
                "「关于 uXueScript」页面：图标、版本、功能介绍和更新内容。",
            ]),
            ReleaseSection(kind: .improved, items: [
                "AI 运行中点刷新网页、回主页、返回或前进，会先弹窗确认，避免误中断任务；空闲时直接执行。",
                "视频倍速改为玻璃分段控件，等待时间增加 0 / 1 / 3 / 5 / 10 秒快捷按钮。",
                "欢迎语按时段、工作日 / 周末和今天的进度挑选，同一时段内不再变来变去。",
                "清除网页数据、恢复出厂设置、删除账号、删除服务商或模型、清空 API Key、清空日志，每次都先确认。",
                "设置、进度、AI 设置、日志的说明文字全面重写。",
            ]),
            ReleaseSection(kind: .fixed, items: [
                "修复 AI 设置页加入新确认框后编译超时的问题（拆分页面代码）。",
            ]),
            ReleaseSection(kind: .known, items: [
                "清空 API Key 后的「已清除」提示偶尔不显示，但 Key 已删除。",
            ]),
        ]),
        BuildRelease(build: 17, date: "2026-12-20", commit: "d951856", notes: [
            "欢迎页进入工作区的过渡更顺滑，不再跳动",
            "倍速和等待时间改用滚轮选择，不用再弹键盘",
            "「今日学习」直接显示当天的数字",
            "改名为正式版 1.0",
        ], sections: [
            ReleaseSection(kind: .added, items: [
                "版本号改为正式版 1.0；脚本版本 2.5.12 单独显示在「关于」里。",
            ]),
            ReleaseSection(kind: .improved, items: [
                "设置 › 课程：视频倍速和等待时间改为展开式滚轮，停下 0.4 秒后自动保存。",
            ]),
            ReleaseSection(kind: .fixed, items: [
                "修复欢迎页切到工作区时整个工作区突然跳一下：切换期间工作区不再缩放，只让欢迎页淡出。",
                "切换前先在欢迎页下面切好「进度」页，再开始淡出，避免动画第一帧卡顿。",
                "「今日学习」的数字不再每次从 0 滚动上来，直接显示当天数值。",
                "修复正式版第一次打包时版本号仍显示 2.5.12 的问题。",
            ]),
        ]),
        BuildRelease(build: 16, date: "2026-12-20", commit: "62bc5d1", notes: [
            "欢迎页改成居中排版，时钟更柔和",
            "修好时钟第一次出现时不模糊浮现和切换时的白闪",
            "倍速和等待时间改用滑块",
            "实验性功能标上「（实验性）」",
        ], sections: [
            ReleaseSection(kind: .improved, items: [
                "欢迎页时钟、日期、欢迎语和账号居中；时钟改为更轻的圆体。",
                "视频倍速只保留 不调整 / 1.0× / 1.5× / 2.0×，旧的更高倍速自动改为 2.0×；等待时间 0–10 秒，每 0.5 秒一档。",
                "后台保活等实验性功能统一标注「（实验性）」。",
            ]),
            ReleaseSection(kind: .fixed, items: [
                "修复时钟第一次出现时没有从模糊中浮现的问题。",
                "修复欢迎页和工作区切换时屏幕顶部（灵动岛附近）和底部闪白。",
                "倍速和等待时间不再弹出没有「完成」键的数字键盘。",
            ]),
        ]),
        BuildRelease(build: 15, date: "2026-12-19", commit: "656b43d", notes: [
            "全新欢迎页：大时钟、日期和两行欢迎语",
            "时钟从模糊中浮现，还会轻微移动防止烧屏",
            "「课程」工具栏按钮回来了",
        ], sections: [
            ReleaseSection(kind: .added, items: [
                "欢迎页新排版：大时钟、「周X · M月D日」、两行欢迎语，「今天」卡片紧跟在账号下面。",
                "时钟和日期每 8 分钟轻微移动几个点，减少烧屏。",
            ]),
            ReleaseSection(kind: .improved, items: [
                "欢迎页各项依次从模糊中浮现。",
                "课程工具栏恢复「欢迎区」「刷新」和运行中刷新前确认。",
            ]),
        ]),
        BuildRelease(build: 14, date: "2026-12-19", commit: "c56c11a", notes: [
            "修复打开应用时闪退",
            "修复点「课程」网页时闪退",
            "课程网页部分恢复到 2.5.12 (7) 的稳定实现",
        ], sections: [
            ReleaseSection(kind: .fixed, items: [
                "修复 2.5.12 (13) 一打开就闪退：应用模型改为在系统启动完成后由应用代理创建一次，界面不再抢先创建它。",
                "修复 2.5.12 (8)–(13) 点「课程」网页任意位置闪退（系统手势处理时插入空对象）：去掉应用自己加的全部系统手势识别器；网页视图改为系统启动完成后才创建；欢迎页只在显示时才挂载；「课程」页和网页容器恢复为 2.5.12 (7) 的实现。",
            ]),
            ReleaseSection(kind: .known, items: [
                "课程工具栏暂时回到 2.5.12 (7) 的样子（没有欢迎区按钮、运行中刷新不确认）；点输入框外不再收起键盘；标签栏滚动时不再缩小。",
            ]),
        ]),
        BuildRelease(build: 13, date: "2026-12-19", commit: "e18a71b", notes: [
            "尝试修复点「课程」网页闪退",
            "深色模式应用图标调整",
        ], sections: [
            ReleaseSection(kind: .improved, items: [
                "深色模式应用图标改为原图放在纯黑背景上。",
            ]),
            ReleaseSection(kind: .fixed, items: [
                "尝试修复点「课程」网页闪退：不再在系统启动前创建网页视图。",
            ]),
            ReleaseSection(kind: .known, items: [
                "无法使用：一打开就闪退（启动时重复加锁）。已在 2.5.12 (14) 修复。",
            ]),
        ]),
        BuildRelease(build: 12, date: "2026-12-19", commit: "9066ca6", notes: [
            "切换页面和开场动画更干净顺滑",
            "新增「动画速度」和「背景配色」",
            "设置里各行对齐更整齐",
            "新增深色和着色风格的应用图标",
        ], sections: [
            ReleaseSection(kind: .added, items: [
                "设置 › 欢迎区与外观：「动画速度」（快 / 标准 / 柔和）和「背景配色」。",
                "深色和着色风格的应用图标。",
            ]),
            ReleaseSection(kind: .improved, items: [
                "切换标签时页面不再先空白一下再出现；欢迎页到「进度」的淡出更快，不再残影。",
                "「欢迎回来」开场期间不再做网页预加载，开场不卡顿。",
                "开关、菜单、数值在各行里对齐；API Key 行显示占位提示。",
                "每个账号第一次显示课程页时自动「回主页」一次（与工具栏按钮相同）。",
            ]),
            ReleaseSection(kind: .fixed, items: [
                "尝试修复 2.5.12 (11) 点「课程」网页闪退：去掉滑动删除用的系统手势和启动预热。",
            ]),
            ReleaseSection(kind: .known, items: [
                "点「课程」网页仍会闪退（与 2.5.12 (11) 相同）。真正原因在 2.5.12 (14) 找到并修复。",
            ]),
        ]),
        BuildRelease(build: 11, date: "2026-12-19", commit: "6af11fa", notes: [
            "只支持 iOS 26，所有页面统一为液态玻璃风格",
            "「进度」页新增「今日学习」",
        ], sections: [
            ReleaseSection(kind: .added, items: [
                "「进度」页顶部新增「今日学习」，数字与欢迎页「今天」一致。",
            ]),
            ReleaseSection(kind: .improved, items: [
                "最低系统要求改为 iOS 26。",
                "进度、AI 设置、设置、日志统一为液态玻璃卡片和同一张背景。",
                "进入工作区时总是先到「进度」页。",
            ]),
            ReleaseSection(kind: .known, items: [
                "无法正常使用「课程」：网页加载完后点任意位置闪退。已在 2.5.12 (14) 修复。",
            ]),
        ]),
        BuildRelease(build: 10, date: "2026-12-19", commit: "b96dce4", notes: [
            "卡片和背景一起依次浮现",
            "「课程」页提前加载，减少白屏",
            "「欢迎回来」开场位置调整",
        ], sections: [
            ReleaseSection(kind: .improved, items: [
                "设置等页面的每一行连同自己的背景一起浮现，不再只有文字在动。",
                "启动后提前加载课程主页；每次显示课程页时检查是否白屏，白屏时自动回主页修复（运行中不修复）。",
                "「欢迎回来」开场放在屏幕上方三分之一处。",
            ]),
            ReleaseSection(kind: .known, items: [
                "点「课程」网页可能闪退（2.5.12 (8)–(13) 共有的问题），已在 2.5.12 (14) 修复。",
            ]),
        ]),
        BuildRelease(build: 9, date: "2026-12-19", commit: "741594c", notes: [
            "切换页面更流畅，不再卡顿",
            "新增「欢迎回来」开场",
            "欢迎页参照锁屏样式重新排版",
            "每一行内容依次浮现",
        ], sections: [
            ReleaseSection(kind: .added, items: [
                "「欢迎回来」开场（可点击跳过）。",
                "设置 › 欢迎区与外观：「页面入场动画」开关。",
            ]),
            ReleaseSection(kind: .improved, items: [
                "工作区页面改回系统原生样式，切换标签不再整页模糊、卡顿。",
                "欢迎页参照锁屏排版：居中日期、大时钟、欢迎语。",
            ]),
            ReleaseSection(kind: .fixed, items: [
                "修复第一次进入「课程」时白屏闪一下。",
            ]),
            ReleaseSection(kind: .known, items: [
                "点「课程」网页可能闪退（2.5.12 (8)–(13) 共有的问题），已在 2.5.12 (14) 修复。",
            ]),
        ]),
        BuildRelease(build: 8, date: "2026-12-19", commit: "cf2df8c", notes: [
            "新增欢迎页：时钟、欢迎语和今天的小结",
            "液态玻璃风格的工作区",
            "刷新和中断加载分成两个按钮",
            "修复第一次加载显示不对",
        ], sections: [
            ReleaseSection(kind: .added, items: [
                "欢迎页：日期、时钟、欢迎语、账号（「账号 N」或备注）、「今天」卡片（学习时长、完成章节、自动答题）和「进去看看」。",
                "后台超过 3 分钟且空闲时，回来先显示欢迎页；运行中不会。",
                "账号备注（设置 › 账号 › 左滑）。",
            ]),
            ReleaseSection(kind: .improved, items: [
                "课程工具栏：回主页、中断加载、刷新分开；运行中刷新先确认。",
                "输入框键盘上方新增「完成」。",
            ]),
            ReleaseSection(kind: .fixed, items: [
                "修复第一次打开时课程主页显示不正常，要手动回主页一次才好。",
            ]),
            ReleaseSection(kind: .known, items: [
                "从这一版到 2.5.12 (13)，点「课程」网页可能闪退（应用加的系统手势与网页冲突），已在 2.5.12 (14) 修复。",
            ]),
        ]),
        BuildRelease(build: 7, date: "2026-12-19", commit: "47577bc", notes: [
            "灵动岛里的章节跟着网页更新，不再停在旧章节",
            "「进度」页的章节显示更准确",
        ], sections: [
            ReleaseSection(kind: .added, items: [
                "日志 › 保活 记录每次章节变化和实时活动更新。",
            ]),
            ReleaseSection(kind: .fixed, items: [
                "修复灵动岛 / 锁屏实时活动有时一直停在旧章节：章节改为综合页面章节事件、课程目录和章节测验三个来源，页面重新加载也不丢。",
                "「进度」页章节标题去掉了容易误解的序号。",
            ]),
        ]),
        BuildRelease(build: 6, date: "2026-12-19", commit: "e917009", notes: [
            "新增网页后台保活（实验性）",
            "「日志」新增「保活」分类",
        ], sections: [
            ReleaseSection(kind: .added, items: [
                "网页后台保活（实验性，默认开启）：用几乎听不到的音频让网页在后台尽量不被暂停；开启时课程视频改为 1% 音量。",
                "网页每 10 秒报一次心跳，「日志 › 保活」可以看到后台是否被暂停过。",
            ]),
            ReleaseSection(kind: .known, items: [
                "iOS 不保证后台一直运行，保活只能尽量。",
            ]),
        ]),
        BuildRelease(build: 5, date: "2026-12-18", commit: "b3e57b2", notes: [
            "课程、作业和考试运行时都会显示实时活动",
            "点实时活动只会打开应用",
        ], sections: [
            ReleaseSection(kind: .improved, items: [
                "实时活动从「开始运行」就显示，内容包括课程、章节进度、当前任务点和 AI 答题进度。",
                "点灵动岛或锁屏实时活动只打开应用，不再跳转页面或切换账号。",
            ]),
        ]),
        BuildRelease(build: 4, date: "2026-12-18", commit: "95ccd56", notes: [
            "新增灵动岛和锁屏实时活动，显示 AI 答题进度",
            "深色模式配色修复",
        ], sections: [
            ReleaseSection(kind: .added, items: [
                "灵动岛和锁屏实时活动，显示 AI 答题进度。",
            ]),
            ReleaseSection(kind: .fixed, items: [
                "深色模式下网页底色和确认卡片颜色修正。",
            ]),
        ]),
        BuildRelease(build: 3, date: "2026-12-18", commit: "8d37792", notes: [
            "修复 API Key 有时保存不上、测试连接失败",
            "API Key 自动保存",
        ], sections: [
            ReleaseSection(kind: .improved, items: [
                "API Key 在测试连接、离开输入框、切换服务商时自动保存；没填 Key 时给出明确提示。",
            ]),
            ReleaseSection(kind: .fixed, items: [
                "修复 API Key 有时保存不上、测试连接提示认证失败：钥匙串不可用时改存到本机文件。",
            ]),
        ]),
        BuildRelease(build: 2, date: "2026-12-18", commit: "1c49d3e", notes: [
            "与桌面版最新的答题和课程脚本同步",
            "新账号自动命名为「账号 N」",
            "删除账号前先确认",
        ], sections: [
            ReleaseSection(kind: .improved, items: [
                "与桌面版最新脚本同步；新账号自动命名为「账号 N」；删除账号前先确认。",
            ]),
            ReleaseSection(kind: .fixed, items: [
                "配置文件某一部分损坏时不再被默认值覆盖（避免账号丢失）。",
                "任务进行中页面重新加载时不再提前允许锁屏。",
                "来电等音频中断后后台保活能自动恢复。",
            ]),
        ]),
        BuildRelease(build: 1, date: "2026-12-18", commit: "563ecb5", notes: [
            "第一个 iOS 版本：原生界面 + 学习通网页",
            "多账号，各自独立登录",
            "AI 答题：作业、考试和章节测验",
        ], sections: [
            ReleaseSection(kind: .added, items: [
                "第一个 iOS 版本：原生界面加学习通网页，脚本与桌面版 2.5.12 相同。",
                "多账号，各自独立登录和保存数据。",
                "AI 答题：作业、考试和章节测验。",
                "课程视频在页面内播放，不会全屏。",
            ]),
        ]),
    ]
}
