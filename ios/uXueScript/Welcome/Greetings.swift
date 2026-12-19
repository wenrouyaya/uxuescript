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

/// Picks a random line of the current slot on every entry to the welcome area, never the same line
/// twice in a row (also across a slot change, when two slots happen to share a line).
struct GreetingPicker {
    private(set) var last: String?

    mutating func pick<R: RandomNumberGenerator>(hour: Int, using generator: inout R) -> String {
        let pool = GreetingSlot.slot(hour: hour).lines
        let candidates = pool.filter { $0 != last }
        let line = candidates.randomElement(using: &generator) ?? pool.first ?? "你好呀"
        last = line
        return line
    }

    mutating func pick(hour: Int) -> String {
        var generator = SystemRandomNumberGenerator()
        return pick(hour: hour, using: &generator)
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
