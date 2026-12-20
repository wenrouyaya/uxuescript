import Foundation

/// Time slots of the welcome greeting (local hour, start inclusive, end exclusive).
enum GreetingSlot: String, CaseIterable {
    case lateNight, morning, forenoon, noon, afternoon, evening, night, midnight

    /// 凌晨 0–5, 早上 5–9, 上午 9–11, 中午 11–13, 下午 13–17, 傍晚 17–19, 晚上 19–23, 深夜 23–24.
    static func slot(hour: Int) -> GreetingSlot {
        switch ((hour % 24) + 24) % 24 {
        case 0..<5: return .lateNight
        case 5..<9: return .morning
        case 9..<11: return .forenoon
        case 11..<13: return .noon
        case 13..<17: return .afternoon
        case 17..<19: return .evening
        case 19..<23: return .night
        default: return .midnight
        }
    }

    var lines: [String] { GreetingLibrary.lines[self] ?? [] }
}

/// The user's greeting pools, verbatim (8 slots × 10 lines).
enum GreetingLibrary {
    static let lines: [GreetingSlot: [String]] = [
        // 凌晨 0–5 点
        .lateNight: [
            "都几点了还不睡呀",
            "这个点还醒着？赶紧睡吧",
            "课挂着就行，人先去睡觉",
            "熬夜伤身，刷完就睡哈",
            "夜猫子你好 🌙",
            "再不睡明天上课要打瞌睡了",
            "手机放下，眼睛要紧",
            "夜深了，动静小点哦",
            "失眠了？那就让它慢慢跑",
            "别熬啦，明天还要早起呢",
        ],
        // 早上 5–9 点
        .morning: [
            "早上好呀 ☀️",
            "早饭吃了没？",
            "起这么早，厉害厉害",
            "早呀，今天也加油",
            "还没睡醒吧，先洗把脸",
            "早八人，辛苦了",
            "早上好，记得吃早餐",
            "今天天气怎么样？",
            "新的一天，慢慢来",
            "赶路的话注意安全哦",
        ],
        // 上午 9–11 点
        .forenoon: [
            "上午好～",
            "上课摸鱼被老师看到可不行哦",
            "课间休息一下吧",
            "上午精神最好，冲一波",
            "喝口水再开始吧",
            "今天的课多不多呀",
            "先刷两节，下午就轻松了",
            "上午好，今天也顺顺利利",
            "别忘了交作业哦",
            "坐久了起来走两步",
        ],
        // 中午 11–13 点
        .noon: [
            "中午好，饭吃了没？",
            "干饭时间到 🍚",
            "先吃饭，课等会儿再说",
            "食堂今天有啥好吃的",
            "吃完饭眯一会儿吧",
            "边吃边挂着也行",
            "午休时间，放松一下",
            "中午好，别饿着肚子",
            "吃饱了才有力气学习",
            "点外卖了吗？",
        ],
        // 下午 13–17 点
        .afternoon: [
            "下午好呀",
            "下午有点犯困？喝口水",
            "挂着让它跑，你忙你的",
            "下午第一节课最难熬了",
            "来杯奶茶续续命 🧋",
            "再坚持一下就放学了",
            "下午好，今天过半啦",
            "困了就趴一会儿",
            "别光坐着，起来活动活动",
            "下午好，进度稳稳的",
        ],
        // 傍晚 17–19 点
        .evening: [
            "放学啦，辛苦了",
            "傍晚好～",
            "晚饭想好吃啥了吗",
            "今天也辛苦啦",
            "先去吃饭，回来再看",
            "外面天快黑了 🌇",
            "歇会儿再继续也不迟",
            "下课了，放松一下吧",
            "傍晚好，今天收获咋样",
            "别急，慢慢刷",
        ],
        // 晚上 19–23 点
        .night: [
            "晚上好呀",
            "今天过得怎么样？",
            "作业写完了没",
            "晚自习辛苦了",
            "晚上好，刷完早点睡哦 🌙",
            "挂上课，去洗个澡吧",
            "今晚少刷点也没事",
            "别熬太晚哈",
            "晚上好，躺着慢慢看",
            "刷完这节就休息吧",
        ],
        // 深夜 23–24 点
        .midnight: [
            "快十二点啦，该睡了",
            "课挂着，人去睡觉",
            "再刷一会儿就睡哈",
            "手机放下吧，它会自己跑",
            "晚安，明天见 💤",
            "明早还有课呢，早点睡",
            "别熬了别熬了",
            "这么晚了，注意眼睛",
            "睡前别刷太久手机哦",
            "晚安，做个好梦",
        ],
    ]
}

/// Build 18: extra greeting lines, each short (≤ 14 characters before its emoji) and ending with
/// exactly one emoji. Mixed into the user's own pools above, by time slot, weekday / weekend,
/// 期末 / 考试季 (December and January) and whether there is any study progress today.
enum GreetingExtras {
    /// More lines per slot (always in the pool).
    static let slot: [GreetingSlot: [String]] = [
        .lateNight: [
            "星星都困了，你也睡吧 ⭐", "夜里凉，记得盖好被子 🌙", "这么晚，喝口温水再睡 🥛",
            "月亮值班，你先下班 🌛", "明天的事明天再说 💤", "夜深了，给眼睛放个假 👀",
            "再看一眼就睡，说好了 🤙", "凌晨啦，被窝在等你 🛏️",
        ],
        .morning: [
            "早安，今天也闪闪发光 ✨", "太阳起床了，你呢 🌅", "早餐吃点热乎的吧 🥣",
            "新的一天，元气满满 💪", "早呀，先伸个懒腰 🙆", "出门前看看天气哦 🌤️",
            "早安，今天会很顺 🍀", "慢慢醒，不着急 ☕",
        ],
        .forenoon: [
            "上午好，状态在线 📚", "效率最高的时段来啦 🚀", "记得多喝水哦 💧",
            "上午好，专注一会儿 🎯", "坐直一点，肩膀放松 🧘", "今天也是靠谱的你 👍",
            "小目标，一个一个来 ✅", "上午的阳光刚刚好 🌞",
        ],
        .noon: [
            "午饭吃点好的 🍜", "中午好，休息一下 😌", "吃饱饱，下午才有劲 🍱",
            "饭后散散步也不错 🚶", "午睡二十分钟刚好 😴", "中午好，晒晒太阳 🌻",
            "别对付午饭啦 🥗", "吃完歇会儿再说 🍵",
        ],
        .afternoon: [
            "下午好，来点水果 🍊", "犯困就起来走走 🌿", "下午茶时间到 🍰",
            "下午好，稳稳前进 🐢", "伸个懒腰，继续加油 🙌", "窗外的云在慢慢飘 ☁️",
            "今天已经很棒啦 🌈", "喝口水，眼睛歇歇 💧",
        ],
        .evening: [
            "傍晚好，晚霞好看吗 🌇", "辛苦一天啦，抱抱 🤗", "晚饭想吃点什么呀 🍲",
            "下课啦，放松一下 🎈", "出去走走，吹吹风 🍃", "今天收获满满吧 🧺",
            "傍晚好，慢慢来 🌆", "先吃饭，别饿着 🍚",
        ],
        .night: [
            "晚上好，今天辛苦啦 🌙", "洗个热水澡放松下 🛁", "晚上好，喝杯热牛奶 🥛",
            "今天的你也很棒 ⭐", "早点休息，明天见 👋", "放首喜欢的歌吧 🎧",
            "晚上好，别太累哦 🫶", "给今天打个满分 💯",
        ],
        .midnight: [
            "快睡吧，梦里见 🌙", "该和今天说晚安啦 💤", "被窝已经暖好了 🛏️",
            "关灯，闭眼，晚安 🌃", "熬夜不好，乖乖睡 🐑", "明天会更好，晚安 🌟",
            "手机也该充电休息 🔋", "今天到此为止吧 😴",
        ],
    ]

    /// Saturday / Sunday.
    static let weekend: [GreetingSlot: [String]] = [
        .lateNight: ["周末也别熬太晚 🌙", "周末夜里，早点睡 💤"],
        .morning: ["周末早安，多睡会儿 😪", "周末的早晨真舒服 🌤️"],
        .forenoon: ["周末上午，慢慢来 ☕", "周末好，出去走走吧 🌳"],
        .noon: ["周末午饭，吃顿好的 🍲", "周末中午，悠闲一下 😌"],
        .afternoon: ["周末下午，晒晒太阳 🌞", "周末愉快，放松点 🎈"],
        .evening: ["周末傍晚，出去逛逛 🛍️", "周末快乐，吃点好的 🍢"],
        .night: ["周末晚上，看部电影 🎬", "周末夜晚，好好休息 🌙"],
        .midnight: ["周末也要早点睡哦 💤", "周末晚安，好梦 🌛"],
    ]

    /// Monday – Friday.
    static let weekday: [GreetingSlot: [String]] = [
        .lateNight: ["工作日别熬夜呀 🌙", "早点睡，白天才有精神 ☀️"],
        .morning: ["工作日早安，冲呀 🏃", "早八加油，你最棒 💪"],
        .forenoon: ["工作日上午，专心点 📖", "周中也要好好的 🍀"],
        .noon: ["工作日午饭别凑合 🍱", "上午辛苦啦，吃饭去 🍚"],
        .afternoon: ["下午的课加油鸭 🦆", "离放学不远啦 ⏰"],
        .evening: ["下课啦，今天辛苦 🎒", "工作日傍晚，歇歇脚 🌇"],
        .night: ["明天还有课，早点睡 🌙", "作业写完就休息 📝"],
        .midnight: ["明天要早起，快睡 ⏰", "工作日别熬夜哦 💤"],
    ]

    /// 期末 / 考试季 (December and January).
    static let exam: [GreetingSlot: [String]] = [
        .lateNight: ["期末再忙也要睡觉 🌙"],
        .morning: ["期末加油，你可以的 📚", "考试季，早餐别落下 🥪"],
        .forenoon: ["期末复习，稳住 ✍️", "考试季，一起加油 💪"],
        .noon: ["复习累了，吃顿好的 🍜"],
        .afternoon: ["期末冲刺，别忘喝水 💧", "考试顺利，逢考必过 🍀"],
        .evening: ["复习一天，辛苦啦 🎒"],
        .night: ["期末别熬太晚哦 🌙", "逢考必过，晚安 🍀"],
        .midnight: ["考试季更要早睡 💤"],
    ]

    /// Nothing studied yet today.
    static let noProgress: [GreetingSlot: [String]] = [
        .morning: ["今天还没开始，不急 🌱"],
        .forenoon: ["今天从这里开始吧 🌱"],
        .noon: ["下午再开始也来得及 ⏳"],
        .afternoon: ["今天还没开张，慢慢来 🐢"],
        .evening: ["今天还没学，来一点 📖"],
        .night: ["今天还没开始，一点点就好 🌱"],
        .midnight: ["今天没学也没关系 🫶"],
    ]

    /// Some progress today.
    static let progress: [GreetingSlot: [String]] = [
        .lateNight: ["学到这么晚，快歇歇 💤"],
        .morning: ["一早就有进度，真棒 🌟"],
        .forenoon: ["今天已经有进度啦 👏"],
        .noon: ["上午有收获，吃饭去 🍚"],
        .afternoon: ["进度在涨，继续保持 📈"],
        .evening: ["今天学得不错哦 🌟"],
        .night: ["今天有进步，真好 🌙"],
        .midnight: ["今天收获满满，晚安 🌛"],
    ]

    /// Every extra line (for tests).
    static var all: [String] {
        [slot, weekend, weekday, exam, noProgress, progress].flatMap { $0.values.flatMap { $0 } }
    }
}

/// Today's study progress as the greeting sees it (nil = unknown).
enum GreetingProgress: String {
    case nothing, studied
}

/// What the greeting depends on. The line is a pure function of this context (build 18): the same
/// day, slot and context always give the same line, so a re-render or a re-entry never flickers.
struct GreetingContext: Equatable {
    var dayKey: String
    var slot: GreetingSlot
    var weekend: Bool
    var examSeason: Bool
    var progress: GreetingProgress?

    init(date: Date, progress: GreetingProgress?, calendar: Calendar = .current) {
        let c = calendar.dateComponents([.year, .month, .day, .hour, .weekday], from: date)
        dayKey = String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
        slot = GreetingSlot.slot(hour: c.hour ?? 0)
        weekend = c.weekday == 1 || c.weekday == 7
        examSeason = c.month == 12 || c.month == 1
        self.progress = progress
    }

    /// The slot's pool: the user's own lines, the extra slot lines, weekday / weekend lines,
    /// 考试季 lines in December / January, and the progress lines.
    var pool: [String] {
        var lines = slot.lines + (GreetingExtras.slot[slot] ?? [])
        lines += (weekend ? GreetingExtras.weekend[slot] : GreetingExtras.weekday[slot]) ?? []
        if examSeason { lines += GreetingExtras.exam[slot] ?? [] }
        switch progress {
        case .nothing?: lines += GreetingExtras.noProgress[slot] ?? []
        case .studied?: lines += GreetingExtras.progress[slot] ?? []
        case nil: break
        }
        return lines
    }

    /// Stable (FNV-1a, not Swift's per-launch seeded Hasher) key of this context.
    var seed: UInt64 {
        let key = "\(dayKey)|\(slot.rawValue)|\(weekend)|\(examSeason)|\(progress?.rawValue ?? "-")"
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in key.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        return hash
    }
}

/// Build 18: the line for a context — deterministic per day + slot (+ weekday/weekend, 考试季,
/// progress), so it stays the same for the whole slot of the day and never flickers.
struct GreetingPicker {
    static func line(for context: GreetingContext) -> String {
        let pool = context.pool
        guard !pool.isEmpty else { return "你好呀" }
        return pool[Int(context.seed % UInt64(pool.count))]
    }

    static func line(at date: Date, progress: GreetingProgress?, calendar: Calendar = .current) -> String {
        line(for: GreetingContext(date: date, progress: progress, calendar: calendar))
    }

    /// Optional 称呼: "小明，早上好呀 ☀️"; blank = the line alone.
    static func compose(_ line: String, nickname: String) -> String {
        let name = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? line : "\(name)，\(line)"
    }

    /// Build 15: the greeting on two lines. With a 称呼: 「称呼，」 then the line; without: the line
    /// broken after its first 「，」 (「晚上好，」/「刷完早点睡哦 🌙」); a line without a comma stays
    /// on one line (second = nil). Text is never changed, only where it breaks.
    static func twoLines(_ line: String, nickname: String) -> (first: String, second: String?) {
        let name = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { return ("\(name)，", line) }
        if let comma = line.firstIndex(of: "，") {
            let head = String(line[...comma])
            let tail = String(line[line.index(after: comma)...]).trimmingCharacters(in: .whitespaces)
            if !tail.isEmpty { return (head, tail) }
        }
        return (line, nil)
    }
}
