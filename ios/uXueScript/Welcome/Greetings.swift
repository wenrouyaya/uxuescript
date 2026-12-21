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

/// The user's own greeting pools (8 slots). Build 19: every line carries at least one emoji
/// (anywhere in the line), and lines about studying (上课 / 刷课 / 作业 / 早八 …) were removed at the
/// user's request — greetings are about everyday life only, never about study.
enum GreetingLibrary {
    static let lines: [GreetingSlot: [String]] = [
        // 凌晨 0–5 点
        .lateNight: [
            "都几点了还不睡呀 😴", "这个点还醒着？赶紧睡吧 🛌", "夜猫子出没 🌙",
            "手机放下，眼睛要紧 👀", "夜深了，动静小点哦 🤫", "别熬啦，明天还要早起呢 ⏰",
        ],
        // 早上 5–9 点
        .morning: [
            "早上好呀 ☀️", "早饭吃了没？ 🥐", "起这么早，厉害厉害 👍",
            "早呀，今天也加油 💪", "还没睡醒吧，先洗把脸 💦", "早上好，记得吃早餐 🥛",
            "今天天气怎么样？ 🌤️", "新的一天，慢慢来 🌱", "赶路的话注意安全哦 🚲",
        ],
        // 上午 9–11 点
        .forenoon: [
            "上午好 🌞", "上午精神最好，冲一波 🚀", "上午好，今天也顺顺利利 🍀",
            "坐久了起来走两步 🚶",
        ],
        // 中午 11–13 点
        .noon: [
            "中午好，饭吃了没？ 🥢", "干饭时间到 🍚", "食堂今天有啥好吃的 🍛",
            "吃完饭眯一会儿吧 😴", "午休时间，放松一下 😌", "中午好，别饿着肚子 🍱",
            "点外卖了吗？ 🛵",
        ],
        // 下午 13–17 点
        .afternoon: [
            "下午好呀 🍵", "下午有点犯困？喝口水 💧", "来杯奶茶续续命 🧋",
            "下午好，今天过半啦 🕒", "困了就趴一会儿 😪", "别光坐着，起来活动活动 🤸",
        ],
        // 傍晚 17–19 点
        .evening: [
            "傍晚好 🌆", "晚饭想好吃啥了吗 🍲", "今天也辛苦啦 🫶",
            "外面天快黑了 🌇",
        ],
        // 晚上 19–23 点
        .night: [
            "晚上好呀 🌙", "今天过得怎么样？ ✨", "别熬太晚哈 ⏰",
        ],
        // 深夜 23–24 点
        .midnight: [
            "快十二点啦，该睡了 🕛", "晚安，明天见 💤", "别熬了别熬了 🙅",
            "这么晚了，注意眼睛 👀", "晚安，做个好梦 🌟",
        ],
    ]
}

/// Extra greeting lines (build 18, doubled and localised in build 19): everyday campus / life
/// talk — 吃饭、外卖、奶茶、宿舍、天气、睡觉、追剧、运动、休息 — never studying. Each line is short
/// (≤ 14 characters, emoji not counted) and has at least one emoji, placed where it reads well.
/// Mixed into the user's own pools above by time slot, weekday / weekend and how busy today was.
enum GreetingExtras {
    /// More lines per slot (always in the pool).
    static let slot: [GreetingSlot: [String]] = [
        // 凌晨 0–5 点
        .lateNight: [
            "夜风轻轻的，早点歇 🍃", "凌晨的城市好安静 🏙️", "床头灯也该关了 💡", "被窝里最暖和 🧣", "闭眼，数到一百 🔢", "打个哈欠就去睡 🥱", "这个点适合做梦 💭", "月亮都打瞌睡了 🌙",
            "星星都困了，快睡吧 ⭐", "夜里凉，记得盖好被子 🌙", "这么晚，喝口温水再睡 🥛",
            "月亮值班，先下班吧 🌛", "明天的事明天再说 💤", "夜深了，给眼睛放个假 👀",
            "再看一眼就睡，说好了 🤙", "凌晨啦，被窝在等着 🛏️", "🌙 夜猫子集合，然后解散睡觉",
            "宿舍熄灯了，屏幕还亮 💡", "凌晨的外卖🛵可不兴点哦", "手机和人都该充电了 🔋",
            "别emo了，睡一觉就好 🫂", "😴 眼皮在打架了吧", "夜里安安静静的，真好 🌌",
            "给自己盖好小被子 🧸", "关掉屏幕，听听雨声 🌧️", "梦里有火锅🍲在等",
            "睡饱了才会更开心 😊", "眼睛说它想下班了 🥺", "🍪 夜宵适可而止哈",
            "枕头已经就位 🛌", "放首歌助眠吧 🎵", "睡不着就数羊🐑吧",
            "窗外的星星在眨眼 ✨", "明天醒来又是新的 🌄", "把烦恼留给明天 🎐",
            "🦉 凌晨三点别想太多", "室友都睡了，小声点 🤫", "熬夜冠军不想要了吧 🏆",
            "再看一集就天亮啦 📺", "💤 晚睡早起不可取", "被窝是最好的充电桩 🛏️",
            "今天的快乐存档一下 💾", "🌃 城市都睡啦", "别跟手机谈恋爱了 📱",
            "深夜放毒禁止 🍗", "凌晨的风有点凉 🍃",
        ],
        // 早上 5–9 点
        .morning: [
            "早安，窗外鸟叫了 🐤", "牙膏挤好了吗 🪥", "热乎的早饭最香 🍞", "今天出门带把伞 ☔", "早安，阳光正好 🌞", "睡眼惺忪也可爱 😪", "早餐来个鸡蛋 🥚", "早起喝杯蜂蜜水 🍯",
            "早安，今天也闪闪发光 ✨", "太阳都起床啦 🌅", "早餐吃点热乎的吧 🥣",
            "新的一天，元气满满 💪", "早呀，先伸个懒腰 🙆", "出门前看看天气哦 🌤️",
            "早安，今天会很顺 🍀", "慢慢醒，不着急 ☕", "☀️ 早安，干饭人",
            "豆浆油条🥢来一套", "早上好，今天穿啥 👕", "🥐 早饭别空腹出门",
            "早安，空气好清新 🌿", "今天也要好好吃饭 🍳", "喝杯温水唤醒身体 💧",
            "早安，笑一个吧 😊", "晨光正好，出发吧 🚌", "🌸 早安，今天也很可爱",
            "头发翘起来了没 💇", "带好钥匙和耳机哦 🔑", "早上好，豆浆还是牛奶 🥛",
            "一口包子一口粥 🥟", "今天降温，加件衣服 🧣", "早起的鸟儿有虫吃 🐦",
            "⏰ 闹钟响第三遍了", "早安，记得带水杯 🥤", "操场上晨跑的人好拼 🏃",
            "今天也是好天气吧 🌈", "早上好，元气上线 🔆", "🧋 早上来杯热奶茶？",
            "食堂的包子🥟冲鸭", "早安，今天也松弛一点 🍃", "快递到了记得取 📦",
            "出门前照照镜子 🪞", "早安，被窝再见 👋",
        ],
        // 上午 9–11 点
        .forenoon: [
            "上午好，阳光明媚 🌻", "窗外的风很舒服 🌬️", "上午好，水杯满了吗 🥤", "揉揉肩膀放松下 💆", "上午好，喝杯柠檬水 🍋", "看看远处，眼睛休息 🌳", "上午好，脚步轻快 🎶", "小鸟在窗外散步 🕊️",
            "记得多喝水哦 💧", "坐直一点，肩膀放松 🧘", "今天也很靠谱 👍",
            "上午的阳光刚刚好 🌞", "上午好，一起加把劲 💪", "窗边的阳光暖暖的 🌤️",
            "上午好，心情不错吧 😄", "🍫 小零食补充能量", "深呼吸，慢慢来 🫧",
            "今天很有精神嘛 🌟", "上午好，眼睛眨一眨 👀", "桌面收拾一下更舒服 🧹",
            "上午的时光过得真快 ⌛", "☕️ 来杯咖啡续命", "上午好，状态拿捏了 🤌",
            "别忘了取快递📦哦", "🗓️ 今天有什么小计划", "离干饭不远啦 🍽️",
            "宿舍阳台晒晒被子 🧺", "上午好，多喝热水 🫖", "🎧 来首歌提提神",
            "伸个懒腰，舒服 🙆", "小确幸：天气真好 🍀", "🐱 楼下的猫又来晒太阳了",
            "今天的穿搭可以 👟", "奶茶🧋还是咖啡，选一个", "🌞 晒晒太阳补补钙",
            "群消息99+了吗 💬", "上午好，电量满格 🔋", "今天也要开开心心 😊",
            "喝口水，润润嗓子 💧", "🍎 来个苹果吧", "上午好，抬头看看天 ☁️",
            "窗外的鸟叽叽喳喳 🐦",
        ],
        // 中午 11–13 点
        .noon: [
            "午饭吃个饱 🍖", "中午好，来碗热汤 🍲", "午饭后别马上趴下 🧘", "中午好，眯一会儿 😪", "饭后溜达一圈 🐾", "中午好，水果吃了吗 🍇", "今天中午吃饺子吗 🥟", "午后阳光暖洋洋 🌤️",
            "午饭吃点好的 🍜", "中午好，休息一下 😌", "吃饱饱，下午才有劲 🍱",
            "饭后散散步也不错 🚶", "午睡二十分钟刚好 😴", "中午好，晒晒太阳 🌻",
            "别对付午饭啦 🥗", "吃完歇会儿再说 🍵", "中午好，今天吃面吗 🍝",
            "饭后一杯茶刚刚好 🍵", "午饭多吃点青菜 🥦", "🧍 食堂排队别着急",
            "中午好，阳光正暖 ☀️", "吃饭别看手机啦 📵", "来份喜欢的盖浇饭 🍛",
            "中午小憩，养养神 💤", "午饭吃饱，心情就好 😋", "🥣 汤要趁热喝哦",
            "饭后水果来一个 🍎", "中午好，歇歇眼睛 🌿", "今天的饭香不香 🍗",
            "慢慢吃，别噎着 🥢", "⏰ 午休闹钟定好了吗", "饭搭子约上了吗 👯",
            "中午好，补充能量 🔋", "一楼还是二楼食堂 🤔", "麻辣烫🌶️安排上",
            "🍜 螺蛳粉了解一下", "外卖到了，冲 🛵", "今天想吃点辣的 🌶️",
            "午饭吃了吗朋友 🍚", "🍱 干饭人干饭魂", "拼单满减凑上了吗 🧾",
            "中午好，回宿舍午睡 🛏️", "冰可乐🥤配炸鸡", "🍉 来块西瓜解解腻",
        ],
        // 下午 13–17 点
        .afternoon: [
            "下午好，来块巧克力 🍫", "午后的猫在打盹 🐈", "下午好，泡杯花茶 🌺", "窗外树影晃悠悠 🌳", "下午好，吃个橘子 🍊", "抻抻脖子，转转头 🦒", "下午的阳光懒洋洋 ☀️", "下午好，心情晴朗 🌞",
            "下午好，来点水果 🍊", "犯困就起来走走 🌿", "下午茶时间到 🍰",
            "下午好，稳稳前进 🐢", "伸个懒腰，继续加油 🙌", "窗外的云在慢慢飘 ☁️",
            "今天已经很棒啦 🌈", "喝口水，眼睛歇歇 💧", "下午好，打个哈欠吧 🥱",
            "困了就洗把脸 💦", "下午的风很温柔 🍃", "🍪 来块小饼干吧",
            "窗外有鸟在叫 🐦", "下午也要元气满满 ⚡", "下午好，记得补水 🥤",
            "揉揉眼睛，望望远方 🔭", "下午好，心情放晴 🌤️", "三点几了，饮茶先 🍵",
            "🌅 阳光斜斜的真好看", "困意来袭，顶住 🛡️", "🧋 下午茶拼单走起",
            "下午好，摸摸小猫 🐈", "☁️ 天上的云像棉花糖", "下午好，听首歌吧 🎶",
            "站起来伸伸腰 🤸", "🍰 小蛋糕治愈一切", "快递驿站🏪去一趟？",
            "球场上好热闹 🏀", "🍦 来支冰淇淋", "下午有点emo？吃点甜的 🍬",
            "空调别开太低 ❄️", "🌻 今天也要向阳生长", "下午好，社团活动去吗 🎸",
            "下午好，摆烂五分钟 🫠",
        ],
        // 傍晚 17–19 点
        .evening: [
            "晚风吹过来了 🌬️", "傍晚好，路灯亮了 🏮", "傍晚好，归途愉快 🚲", "晚饭来碗面条吧 🍝", "天边的云橘橘的 🧡", "傍晚好，抱抱自己 🫂", "饭后散步消消食 👣", "傍晚的鸟在回巢 🐦",
            "傍晚好，晚霞好看吗 🌇", "辛苦一天啦，抱抱 🤗", "晚饭想吃点什么呀 🍲",
            "出去走走，吹吹风 🍃", "傍晚好，慢慢来 🌆", "先吃饭，别饿着 🍚",
            "傍晚的天空粉粉的 🌸", "晚饭吃点热乎的 🍜", "散散步，看看晚霞 🌅",
            "今天也平安结束啦 🙏", "🍃 傍晚好，风很舒服", "回去路上慢慢走 🚶",
            "晚饭后来点水果 🍉", "🎁 给自己一点奖励吧", "傍晚好，放首歌吧 🎶",
            "天黑前回宿舍哦 🏠", "晚饭吃饺子怎么样 🥟", "傍晚好，伸伸胳膊 🙌",
            "夕阳把云染红了 🌇", "🤔 晚上想做点什么", "先歇会儿，喝口水 💧",
            "傍晚好，心情轻松 🎈", "操场夜跑走起 🏃", "🌆 来个校园 city walk",
            "晚饭去吃烧烤吗 🍢", "小吃街走一圈 🍡", "傍晚好，奶茶第二杯半价 🧋",
            "🍲 晚上吃火锅吗", "出门记得带伞 ☂️", "傍晚好，天凉加件衣 🧥",
            "晚霞拍照🌇发朋友圈", "🐶 路边的小狗好可爱", "晚饭别吃太撑哦 🍽️",
            "傍晚好，社团见 🎤", "夕阳下的风好温柔 🌾", "去超市补点零食 🛒",
        ],
        // 晚上 19–23 点
        .night: [
            "晚上好，泡杯热茶 🍵", "晚上好，揉揉眼睛 👀", "今晚的月亮好亮 🌕", "晚上好，热水澡安排 🚿", "看部轻松的剧吧 📺", "晚上好，零食少吃点 🍪", "晚上好，拉伸一下 🧘", "今晚早点放下手机 📵",
            "晚上好，今天辛苦啦 🌙", "洗个热水澡放松下 🛁", "晚上好，喝杯热牛奶 🥛",
            "今天也很棒呀 ⭐", "早点休息，明天见 👋", "放首喜欢的歌吧 🎧",
            "晚上好，别太累哦 🫶", "给今天打个满分 💯", "晚上好，泡个脚吧 🦶",
            "🌕 今晚月亮圆不圆", "晚上好，喝杯热饮 ☕", "看会儿闲书再睡吧 📖",
            "今天辛苦了，抱抱 🤗", "晚上好，护肤了吗 🧴", "给家里打个电话吧 📞",
            "🌬️ 晚风轻轻吹", "今晚早点躺下 🛌", "晚上好，心情如何 💭",
            "写写日记吧 📓", "眼睛累了就闭一会 😌", "🍢 晚上好，吃点夜宵吗",
            "明天的计划想好了吗 🗒️", "🕯️ 晚上的时间慢一点", "关灯前看看星星 🌠",
            "宿舍夜聊开始了吗 💬", "🎮 开黑一把就睡", "追剧📺别追太晚",
            "洗完澡香香的 🧼", "晚上好，敷个面膜 🧖", "🍿 来部电影放松下",
            "和室友点个夜宵吧 🍗", "今晚的风有点甜 🍬", "晚上好，记得收衣服 👕",
            "熄灯前洗漱好哦 🪥", "🎧 戴上耳机，世界安静了", "今天的情绪价值拉满 💖",
            "给手机也充上电 🔌", "晚上好，热水袋准备好 ♨️", "抱着玩偶看剧 🧸",
            "晚上好，追番时间到 🎬", "今天也是可爱的一天 🌙",
        ],
        // 深夜 23–24 点
        .midnight: [
            "快去洗漱睡觉 🪥", "晚安，愿有好梦 🌙", "灯一关，世界安静了 🌃", "今天就聊到这吧 💬", "被窝在招手了 🛏️", "夜深人静，好眠 🌌", "睡前别喝太多水 💧", "抱着枕头就睡吧 😴",
            "快睡吧，梦里见 🌙", "该和今天说晚安啦 💤", "被窝已经暖好了 🛏️",
            "关灯，闭眼，晚安 🌃", "熬夜不好，乖乖睡 🐑", "明天会更好，晚安 🌟",
            "手机也该充电休息 🔋", "今天到此为止吧 😴", "十二点前睡最好 🕚",
            "晚安，好梦连连 🌌", "🌙 今天就到这里啦", "闭上眼睛，放空 🫧",
            "被子盖好，别着凉 🧸", "明天又是元气一天 🌅", "睡个好觉吧 😴",
            "晚安，月亮也睡了 🌛", "手机放远一点哦 📱", "晚安，明天会很好 🍀",
            "深呼吸，慢慢睡 🌬️", "夜深了，晚安 🌃", "🎠 快去梦里玩吧",
            "闹钟定好就睡 ⏰", "💡 灯关掉，晚安啦", "放下手机，抱抱枕头 🛏️",
            "晚安，好好休息 💤", "宿舍熄灯了吧 🌑", "🎮 再来一局？不了睡吧",
            "追剧的明天再追 📺", "夜宵吃完记得漱口 🪥", "晚安，做个甜甜的梦 🍭",
            "今天的不开心清零 🧹", "😪 熬夜会变成熊猫眼", "黑眼圈要找上门了 🐼",
            "耳机摘了吧，晚安 🎧", "🛌 躺平是这个点的正事", "群聊先免打扰吧 🔕",
            "晚安玛卡巴卡 🌸", "今天也辛苦了，晚安 🫶", "星星都下班了 ⭐",
        ],
    ]

    /// Saturday / Sunday.
    static let weekend: [GreetingSlot: [String]] = [
        .lateNight: ["周末也别熬太晚 🌙", "周末夜里，早点睡 💤", "周末夜里也要睡饱 😴", "🌃 周末熬夜也要适度"],
        .morning: ["周末早安，多睡会儿 😪", "周末的早晨真舒服 🌤️", "周末早午餐🥞走起", "🐣 周末也起这么早呀"],
        .forenoon: ["周末上午，慢慢来 ☕", "周末好，出去走走吧 🌳", "周末晒被子🧺好天气", "🎡 周末约朋友玩吧"],
        .noon: ["周末午饭，吃顿好的 🍲", "周末中午，悠闲一下 😌", "周末午饭换换口味 🍣", "🍔 周末来顿汉堡"],
        .afternoon: ["周末下午，晒晒太阳 🌞", "周末愉快，放松点 🎈", "📺 周末下午追部剧", "周末午后🧋喝杯奶茶"],
        .evening: ["周末傍晚，出去逛逛 🛍️", "周末快乐，吃点好的 🍢", "🌆 周末傍晚看晚霞", "周末去小吃街🍡逛逛"],
        .night: ["周末晚上，看部电影 🎬", "周末夜晚，好好休息 🌙", "🎮 周末夜晚开黑去", "周末晚上🛋️躺平一下"],
        .midnight: ["周末也要早点睡哦 💤", "周末晚安，好梦 🌛", "周末夜深，该睡啦 😴", "🌙 周末也别太晚睡"],
    ]

    /// Monday – Friday.
    static let weekday: [GreetingSlot: [String]] = [
        .lateNight: ["工作日别熬夜呀 🌙", "早点睡，白天才有精神 ☀️", "🛌 工作日凌晨，快去睡", "明天周几来着？先睡 😴"],
        .morning: ["周中早安，冲鸭 🦆", "☀️ 又是元气满满的一天", "工作日早安，吃好早饭 🍳", "周一到周五也要开心 ✊"],
        .forenoon: ["周中也要好好的 🍀", "工作日上午，喝口水 💧", "🌤️ 周中的上午也不错", "离周末又近一天啦 📅"],
        .noon: ["工作日午饭别凑合 🍱", "🍛 工作日中午好好吃饭", "午饭后歇一会儿 😪", "周中干饭也要认真 🍚"],
        .afternoon: ["离周末不远啦 ⏰", "工作日下午，再坚持下 💪", "⚡ 下午也要有精神", "周中下午来杯茶 🍵"],
        .evening: ["工作日傍晚，歇歇脚 🌇", "🍵 工作日傍晚放松下", "今天也圆满结束啦 🎉", "周中晚饭吃点好的 🍜"],
        .night: ["🌙 工作日晚上早点歇", "明天还要早起，早点睡 ⏰", "工作日晚上，泡泡脚 🦶", "周中晚上别熬太久 🫶"],
        .midnight: ["明天要早起，快睡 ⏰", "工作日别熬夜哦 💤", "💤 工作日深夜，快睡吧", "明早还要早起，晚安 🌛"],
    ]

    /// A quiet day so far (nothing recorded today): relaxed lines, nothing about studying.
    static let noProgress: [GreetingSlot: [String]] = [
        .lateNight: ["今天就安安静静地过 🌙", "🍵 慢慢来，不着急"],
        .morning: ["今天慢慢开始就好 ☀️", "🌱 不慌，一切刚刚好"],
        .forenoon: ["🌼 悠闲的上午也很好", "不着急，享受当下 🍃"],
        .noon: ["吃饱饭再说 🍙", "🐢 慢慢悠悠也挺好"],
        .afternoon: ["下午也可以很松弛 🌤️", "🛋️ 偷得浮生半日闲"],
        .evening: ["今天轻轻松松的 🎐", "🌇 慢下来看看晚霞"],
        .night: ["今晚就好好放松 ✨", "🫧 什么都不想也很好"],
        .midnight: ["安安心心睡一觉 🌅", "🌙 今天也很好，晚安"],
    ]

    /// A busy day (something recorded today): warm "辛苦啦" lines, nothing about studying.
    static let progress: [GreetingSlot: [String]] = [
        .lateNight: ["今天辛苦啦，快歇歇 💤", "😴 忙了一天，该睡了"],
        .morning: ["一早就元气满满 🐝", "🌟 今天开局不错哦"],
        .forenoon: ["上午好充实呀 🌼", "👏 忙碌的上午辛苦啦"],
        .noon: ["忙了一上午，好好吃饭 🍱", "🍚 先干饭，补补能量"],
        .afternoon: ["今天越来越好了 🌈", "☕ 忙了半天，歇一下"],
        .evening: ["今天好充实呀 🎯", "🍜 忙完了，吃顿好的"],
        .night: ["今天表现很棒 👏", "🛁 忙了一天，泡个澡"],
        .midnight: ["今天很充实，晚安 🏅", "🌛 辛苦的一天结束啦"],
    ]

    /// 1.2 Beta (28): lines that fit any time of day, mixed into every slot's pool.
    static let anytime: [String] = [
        "慢慢来，比较快 🐢", "记得多喝热水 ♨️", "抬头看看窗外吧 🪟", "深呼吸，放轻松 🫁",
        "保持好心情 🌈", "给自己点个赞 👍", "值得被温柔对待 🌷", "嗨，欢迎回来 👋",
        "又见面啦 😄", "来啦来啦 🎉", "一切都会好起来 🍀", "累了就歇一会儿 ☁️",
        "生活要有点甜 🧁", "记得好好吃饭 🍚", "眨眨眼，放松一下 😌", "心情好，天气也好 ⛅",
        "小猫说今天要开心 🐱", "喝口水再出发 💧", "坐姿端正一点 🪑", "别忘了按时吃饭 🥢",
        "笑一笑，十年少 😁", "今天也元气满满 ⚡", "平平淡淡也很好 🫖", "好运正在路上 🛤️",
        "保持热爱 💖", "做个快乐小孩 🎈", "欢迎回来，坐会儿 🛋️", "手机别贴太近哦 📱",
        "开心最重要 🥳", "照顾好自己 🤍", "风里有花香 🌼", "世界很大，慢慢逛 🗺️",
        "日子慢慢过 ⏳", "好好爱自己 💝", "今天也是好日子 🌟", "放轻松，一切顺利 🍃",
    ]

    /// Every extra line (for tests).
    static var all: [String] {
        [slot, weekend, weekday, noProgress, progress].flatMap { $0.values.flatMap { $0 } } + anytime
    }
}

/// Today's study progress as the greeting sees it (nil = unknown).
enum GreetingProgress: String {
    case nothing, studied
}

/// What the greeting depends on: time slot, weekday / weekend and how busy today was. 1.2 Beta
/// (28): the line itself is picked at random from this pool on every entry (`GreetingPicker.pick`).
struct GreetingContext: Equatable {
    var dayKey: String
    var slot: GreetingSlot
    var weekend: Bool
    var progress: GreetingProgress?

    init(date: Date, progress: GreetingProgress?, calendar: Calendar = .current) {
        let c = calendar.dateComponents([.year, .month, .day, .hour, .weekday], from: date)
        dayKey = String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
        slot = GreetingSlot.slot(hour: c.hour ?? 0)
        weekend = c.weekday == 1 || c.weekday == 7
        self.progress = progress
    }

    /// The slot's pool: the user's own lines, the extra slot lines, weekday / weekend lines, the
    /// quiet-day / busy-day lines and (1.2 Beta (28)) the any-time lines.
    var pool: [String] {
        var lines = slot.lines + (GreetingExtras.slot[slot] ?? [])
        lines += (weekend ? GreetingExtras.weekend[slot] : GreetingExtras.weekday[slot]) ?? []
        switch progress {
        case .nothing?: lines += GreetingExtras.noProgress[slot] ?? []
        case .studied?: lines += GreetingExtras.progress[slot] ?? []
        case nil: break
        }
        return lines + GreetingExtras.anytime
    }
}

/// 1.2 Beta (28): the lines shown most recently (newest last), persisted in UserDefaults, so a new
/// launch never shows the same line as the one before and avoids the last few.
struct GreetingHistory: Equatable {
    static let defaultsKey = "uxs.greeting.recent"
    static let keep = 5
    var recent: [String] = []

    mutating func record(_ line: String) {
        recent.removeAll { $0 == line }
        recent.append(line)
        if recent.count > Self.keep { recent.removeFirst(recent.count - Self.keep) }
    }

    static func load(from defaults: UserDefaults = .standard) -> GreetingHistory {
        let stored = defaults.stringArray(forKey: defaultsKey) ?? []
        return GreetingHistory(recent: Array(stored.suffix(keep)))
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(recent, forKey: Self.defaultsKey)
    }
}

/// 1.2 Beta (28): a random line on every launch / entry to the welcome area (build 18–27 used one
/// fixed line per day + slot, so a relaunch in the same slot showed the same line). The line stays
/// put while that welcome entry is on screen (LayerModel picks once per entry), so it never flickers.
struct GreetingPicker {
    static let fallback = "嗨，欢迎回来 👋"

    /// Random line from `pool`, never the last shown line and, when the pool allows, none of the
    /// recent ones.
    static func pick<R: RandomNumberGenerator>(from pool: [String], history: GreetingHistory,
                                               using rng: inout R) -> String {
        guard !pool.isEmpty else { return fallback }
        var candidates = pool.filter { !history.recent.contains($0) }
        if candidates.isEmpty { candidates = pool.filter { $0 != history.recent.last } }
        if candidates.isEmpty { candidates = pool }
        return candidates.randomElement(using: &rng) ?? fallback
    }

    static func pick<R: RandomNumberGenerator>(for context: GreetingContext, history: GreetingHistory,
                                               using rng: inout R) -> String {
        pick(from: context.pool, history: history, using: &rng)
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
