#!/usr/bin/env python3
"""1.2 (34): audit of every animated icon row of the app, generated from the Swift sources.

Finds every call site of the icon wrappers (SettingsIcon, TappableAnimatedSymbol, AnimatedSymbol and
the rows that build them: SettingsNavRow, BoolSettingRow / optionToggle, ExpandValueRow,
FeatureRows / FeatureToggleRow, AboutRow, the 使用说明 groups), resolves each symbol through the data
tables (SettingsPage.symbol, SettingsSymbols.fixedRows, FeatureCatalog, UsageGuide, AboutContent),
and checks that
  * the wrappers go through AnimatedSymbol with autoPlay on (→ IconVisibilityGate),
  * every page that draws a row sits in a GlassPageStack (the gate's viewport),
  * every symbol has a part drawing (badges) or a glyph choreography,
  * no other SF Symbol in these pages is drawn as a row icon (only listed accessory glyphs).

  icon_audit.py --markdown OUT.md --swift OUT.swift   write the table and the test catalog
  icon_audit.py --check                               exit 1 on any problem or a stale catalog
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))  # ios/
APP = os.path.join(ROOT, "uXueScript")
CATALOG = os.path.join(ROOT, "Tests", "WelcomeLogicTests", "IconRows.generated.swift")


def read(rel):
    with open(os.path.join(APP, rel), encoding="utf-8") as f:
        return f.read()


# ---------- data tables ----------
choreo_src = read("Welcome/IconChoreography.swift")
table_src = choreo_src[choreo_src.index("static let table"):]
CHOREO = {}
for m in re.finditer(r'^\s*"([^"]+)": IconChoreo\((.*?)summary: "([^"]*)"\)', table_src, re.S | re.M):
    CHOREO[m.group(1)] = m.group(3)

part_src = read("Welcome/PartIcons.swift")
PARTS = {}
PART_NAMES = {}
for m in re.finditer(r'PartIcon\(symbol: "([^"]+)", parts: \[(.*?)\], summary: "([^"]*)"\)', part_src, re.S):
    PARTS[m.group(1)] = m.group(3)
    PART_NAMES[m.group(1)] = re.findall(r'part\("([^"]+)"', m.group(2))

# 1.3 Beta (37): the custom tab bar's icons (TabBarIcons, played on every tap of their tab).
TAB_ICONS = {}
_tab_at = part_src.find("enum TabBarIcons")
if _tab_at >= 0:
    for m in re.finditer(r'PartIcon\(symbol: "([^"]+)", parts: \[(.*?)\], summary: "([^"]*)"\)', part_src[_tab_at:], re.S):
        TAB_ICONS[m.group(1)] = m.group(3)
        PART_NAMES[m.group(1)] = re.findall(r'part\("([^"]+)"', m.group(2))
tabmodel_src = read("Welcome/TabBarModel.swift")
TAB_ITEMS = re.findall(r'TabBarItem\(id: "(\w+)", title: "([^"]+)", icon: "([^"]+)"\)', tabmodel_src)

layout_src = read("Welcome/SettingsLayout.swift")
_fixed_at = choreo_src.index("static let fixedRows")
FIXED = dict(re.findall(r'"([A-Za-z]+)": "([a-z0-9.]+)"', choreo_src[_fixed_at:choreo_src.index("\n    ]", _fixed_at)]))

page_sym_block = layout_src[layout_src.index("var symbol: String"):layout_src.index("var color: String")]
PAGE_SYMBOL = dict(re.findall(r'case \.(\w+): return "([^"]+)"', page_sym_block))
page_title_block = layout_src[layout_src.index("var title: String"):layout_src.index("var symbol: String")]
PAGE_TITLE = dict(re.findall(r'case \.(\w+): return "([^"]+)"', page_title_block))
root_groups = re.search(r"static let rootGroups: \[\[SettingsPage\]\] = (\[.*?\]\])", layout_src).group(1)
ROOT_ORDER = re.findall(r"\.(\w+)", root_groups)

features_src = read("Welcome/Features.swift")
FEATURES = []  # (id, title, symbol, group)
for m in re.finditer(r'FeatureEntry\(key: \\\.(\w+), id: "(\w+)", title: "([^"]+)", symbol: "([^"]+)", color: "\w+",\s*group: \.(\w+)', features_src):
    FEATURES.append((m.group(2), m.group(3), m.group(4), m.group(5)))

guide_src = read("Welcome/UsageGuide.swift")
GUIDE = re.findall(r'GuideSection\(title: "([^"]+)", symbol: "([^"]+)"', guide_src)

about_src = read("UI/AboutView.swift")
ABOUT = [(t, s) for s, t in re.findall(r'Feature\(symbol: "([^"]+)", title: "([^"]+)"', about_src)]

# ---------- wrappers go through the gate ----------
icon_src = read("UI/SettingsIcon.swift")
problems = []


def body_of(src, decl):
    i = src.index(decl)
    j = src.index("\n}\n", i)
    return src[i:j]


settings_icon = body_of(icon_src, "struct SettingsIcon: View")
tappable = body_of(icon_src, "struct TappableAnimatedSymbol: View")
animated = body_of(icon_src, "struct AnimatedSymbol: View")
if "AnimatedSymbol(symbol: symbol, id: namespace + (iconKey.map { $0 + \".\" } ?? \"\") + title," not in settings_icon:
    problems.append("SettingsIcon does not draw AnimatedSymbol")
if "AnimatedSymbol(symbol: symbol, id: id, replay: 0, size: RowMetrics.plainPartIconSize)" not in tappable:
    problems.append("TappableAnimatedSymbol does not draw a part-icon AnimatedSymbol")
# 1.2 (35): AnimatedSymbol draws EVERY symbol that has a part drawing as parts (badge or not).
for needle in ["private var part: PartIcon? { PartIconLibrary.played[symbol] }", "if let part {", "PartIconView(icon: part,"]:
    if needle not in animated:
        problems.append("AnimatedSymbol does not always draw part icons: " + needle)
for needle in ["var autoPlay = true", "if autoPlay && motionOn", "IconVisibilityGate.measured(", "box.gate.update(",
               "box.gate.appeared()", "box.gate.newVisit(", "box.gate.scrollChanged("]:
    if needle not in animated:
        problems.append("AnimatedSymbol gate path missing: " + needle)
for wrapper in (settings_icon, tappable):
    if "autoPlay" in wrapper:
        problems.append("a row wrapper turns autoPlay off")
GATE = "AnimatedSymbol(autoPlay) → IconVisibilityGate (GlassPageStack viewport, ≥60 %, after push, once per visit)"
GATE_COVER = "AnimatedSymbol(autoPlay: false) → plays when the cover appears / on tap (not a page row)"
GATE_TAB = "TabIconAnimator → frame images in the system tab bar label; plays on every selection-setter call (re-taps too); no touches"

# ---------- pages ----------
PAGES = {
    "SettingsView": "设置（首页）",
    "AccountSettingsPage": "账号", "RunSettingsPage": "运行", "AutomationSettingsPage": "AI",
    "MotionSettingsPage": "动画", "LiveActivitySettingsPage": "实时活动", "WelcomeSettingsPage": "欢迎区与外观",
    "PrivacySettingsPage": "隐私与数据", "AboutSettingsPage": "关于", "AboutView": "关于 uXueScript",
    "UsageGuideView": "使用说明", "StudyOverviewEntry": "进度（学习总览卡片）", "AISettingsView": "AI 设置（标签页）",
    "AnswerCacheSection": "AI 设置（标签页）",
}
UI_FILES = sorted(f for f in os.listdir(os.path.join(APP, "UI")) if f.endswith(".swift"))
SOURCES = {f: read("UI/" + f) for f in UI_FILES}


def struct_at(src, pos):
    best = None
    for m in re.finditer(r"^(?:private |fileprivate )?struct (\w+)", src, re.M):
        if m.start() < pos:
            best = m.group(1)
    return best


def struct_src(name):
    for f, src in SOURCES.items():
        m = re.search(r"^(?:private |fileprivate )?struct " + name + r"\b", src, re.M)
        if m:
            end = src.find("\n}\n", m.start())
            return f, src[m.start():end]
    return None, ""


def in_glass_stack(struct):
    _, src = struct_src(struct)
    if struct in ("StudyOverviewEntry",):
        return "GlassPageStack" in SOURCES["ProgressTabView.swift"] and "StudyOverviewEntry(order:" in SOURCES["ProgressTabView.swift"]
    if struct == "AnswerCacheSection":
        return "GlassPageStack" in SOURCES["AISettingsView.swift"]
    return "GlassPageStack" in src or "SettingsSubPage(" in src


rows = []  # (page, title, symbol, badge, source)


def add(page_struct, title, symbol, badge, where):
    page = PAGES.get(page_struct)
    if page is None:
        problems.append(f"icon row in unknown page {page_struct}: {title} ({where})")
        page = page_struct
    if not in_glass_stack(page_struct):
        problems.append(f"{page}: not inside a GlassPageStack ({where})")
    rows.append((page, title, symbol, badge, where))


def feature_group_rows(page_struct, group, where):
    for fid, title, symbol, g in FEATURES:
        if g == group:
            add(page_struct, title, symbol, True, where + f" · FeatureCatalog .{group}")


handled = set()
for f, src in SOURCES.items():
    if f in ("SettingsIcon.swift", "PartIconView.swift"):
        continue
    for m in re.finditer(r"\b(SettingsIcon|TappableAnimatedSymbol|AnimatedSymbol|BoolSettingRow|optionToggle|ExpandValueRow|FeatureRows|SettingsNavRow|AboutRow)\(", src):
        kind = m.group(1)
        line = src.count("\n", 0, m.start()) + 1
        where = f"UI/{f}:{line}"
        struct = struct_at(src, m.start())
        call = src[m.start():m.start() + 400]
        if kind == "SettingsIcon":
            lit = re.match(r'SettingsIcon\("([^"]+)", symbol: "([^"]+)"', call)
            fixed = re.match(r'SettingsIcon\("([^"]+)", symbol: SettingsSymbols\.symbol\("(\w+)"\)', call)
            const = re.match(r'SettingsIcon\(StudyOverviewText\.title, symbol: "([^"]+)"', call)
            if lit:
                add(struct, lit.group(1), lit.group(2), True, where)
            elif fixed:
                add(struct, fixed.group(1), FIXED.get(fixed.group(2), "?" + fixed.group(2)), True, where)
            elif const:
                add(struct, "学习总览", const.group(1), True, where)
            elif struct in ("SettingsNavRow", "BoolSettingRow", "FeatureToggleRow", "ExpandValueRow", "DrawerHeaderRow"):
                handled.add(struct)  # expanded at its own call sites
            elif re.match(r'SettingsIcon\(model, symbol: "square\.stack\.3d\.up\.fill"', call):
                # 1.3 Beta (43): one row per model in the provider list (title is the model name at runtime).
                add(struct, "模型（每个条目）", "square.stack.3d.up.fill", True, where)
            else:
                problems.append(f"unresolved SettingsIcon at {where}")
        elif kind == "TappableAnimatedSymbol":
            fixed = re.match(r'TappableAnimatedSymbol\(symbol: SettingsSymbols\.symbol\("(\w+)"\), id: "([^"]+)"', call)
            lit = re.match(r'TappableAnimatedSymbol\(symbol: "([^"]+)", id: "([^"]+)"', call)
            if struct == "UsageGuideView":
                for title, symbol in GUIDE:
                    add("UsageGuideView", title, symbol, False, where + " · UsageGuide.sections")
            elif struct == "AboutRow":
                for title, symbol in ABOUT:
                    add("AboutView", title, symbol, False, where + " · AboutContent.features")
            elif fixed:
                titles = {"newAccount": "新建账号", "releaseHistory": "版本更新历史"}
                add(struct, titles.get(fixed.group(1), fixed.group(1)), FIXED[fixed.group(1)], False, where)
            elif lit:
                titles = {"about.disclaimer": "免责声明"}
                add(struct, titles.get(lit.group(2), lit.group(2)), lit.group(1), False, where)
            else:
                problems.append(f"unresolved TappableAnimatedSymbol at {where}")
        elif kind == "AnimatedSymbol":
            if "autoPlay: false" in call and f == "CourseCoverView.swift":
                rows.append(("课程封面", "封面图标", "(6 cover symbols)", True, where))
            else:
                problems.append(f"direct AnimatedSymbol at {where}")
        elif kind == "BoolSettingRow" and struct != "BoolSettingRow":
            mm = re.match(r'BoolSettingRow\(title: "([^"]+)", id: "(\w+)"', call)
            if mm:
                add(struct, mm.group(1), FIXED.get(mm.group(2), "?" + mm.group(2)), True, where)
            elif not call.startswith("BoolSettingRow(title: title, id: id"):
                problems.append(f"unresolved BoolSettingRow at {where}")
        elif kind == "optionToggle":
            mm = re.match(r'optionToggle\("([^"]+)", id: "(\w+)"', call)
            if mm:
                add(struct, mm.group(1), FIXED.get(mm.group(2), "?" + mm.group(2)), True, where)
        elif kind == "ExpandValueRow" and struct != "ExpandValueRow":
            mm = re.match(r'ExpandValueRow\(title: "([^"]+)", symbol: SettingsSymbols\.symbol\("(\w+)"\)', call)
            if mm:
                add(struct, mm.group(1), FIXED[mm.group(2)], True, where)
            else:
                problems.append(f"unresolved ExpandValueRow at {where}")
        elif kind == "FeatureRows" and struct != "FeatureRows":
            mm = re.match(r"FeatureRows\(page: \.(\w+), section: ([^)]+)\)", call)
            group = None
            if mm:
                if mm.group(1) == "run":
                    group = {"SettingsLayout.courseSection": "course", "SettingsLayout.runSection": "run"}.get(mm.group(2))
                elif mm.group(1) == "ai":
                    group = {"SettingsLayout.answerFlowSection": "answerFlow"}.get(mm.group(2))
                else:
                    group = {"motion": "motion", "liveActivity": "liveActivity"}.get(mm.group(1))
            if group is None:
                problems.append(f"unresolved FeatureRows at {where}")
            elif (struct, group) not in handled:
                handled.add((struct, group))
                feature_group_rows(struct, group, where)
        elif kind == "SettingsNavRow" and struct == "SettingsView":
            for page in ROOT_ORDER:
                add("SettingsView", PAGE_TITLE[page], PAGE_SYMBOL[page], True, where + " · SettingsPage.rootGroups")

# 1.3 Beta (43): AI 设置 drawer headers (DrawerHeaderRow) carry SettingsIcon too; expand their call sites.
drawer_titles = dict(re.findall(r'case \.(\w+): return "([^"]+)"', SOURCES["SettingsDrawer.swift"]))
drawer_sources = dict(SOURCES)
drawer_sources["DeepSeekViews.swift"] = read("DeepSeek/DeepSeekViews.swift")
for f, src in drawer_sources.items():
    for m in re.finditer(r'DrawerHeaderRow\(([^;]*?)\)\s*(?:\{|\n)', src, re.S):
        call = m.group(1)
        sm = re.search(r'symbol: "([^"]+)"', call)
        dm = re.search(r'AIDrawer\.(\w+)\.title', call)
        if sm and dm and dm.group(1) in drawer_titles:
            line = src.count("\n", 0, m.start()) + 1
            add("AISettingsView", drawer_titles[dm.group(1)], sm.group(1), True, f"UI/{f}:{line} · DrawerHeaderRow")

# AI 设置 tab: AnswerCacheSection's FeatureToggleRows (.ai group).
if "ForEach(FeatureCatalog.entries(in: .ai)" in SOURCES["FeatureSettings.swift"]:
    feature_group_rows("AnswerCacheSection", "ai", "UI/FeatureSettings.swift · AnswerCacheSection")

# 1.3 Beta (44): AI 设置整页图标去重. Every fixed row (including DeepSeek rows and drawer headers)
# must have its own symbol; only the dynamic model list may repeat its glyph, and then each row
# changes colour instead.
ai_fixed = []
for f in ("UI/AISettingsView.swift", "UI/FeatureSettings.swift", "UI/SettingsDrawer.swift", "DeepSeek/DeepSeekViews.swift"):
    src = SOURCES.get(f) or read(f)
    for m in re.finditer(r'SettingsIcon\("([^"]+)", symbol: "([^"]+)"', src):
        ai_fixed.append((m.group(1), m.group(2), f))
for f, src in drawer_sources.items():
    for m in re.finditer(r'DrawerHeaderRow\(([^;]*?)\)\s*(?:\{|\n)', src, re.S):
        call = m.group(1)
        sm = re.search(r'symbol: "([^"]+)"', call)
        dm = re.search(r'AIDrawer\.(\w+)\.title', call)
        if sm and dm and dm.group(1) in drawer_titles:
            ai_fixed.append((drawer_titles[dm.group(1)], sm.group(1), f))
for fid, title, symbol, group in FEATURES:
    if group == "ai":
        ai_fixed.append((title, symbol, "Welcome/Features.swift"))
ai_seen = {}
for title, symbol, where in ai_fixed:
    if symbol in ai_seen:
        other = ai_seen[symbol]
        problems.append(f"AI 设置图标重复: 「{title}」与「{other[0]}」都用 {symbol} ({where} / {other[1]})")
    else:
        ai_seen[symbol] = (title, where)
model_glyphs = set(re.findall(r'SettingsIcon\(model, symbol: "([^"]+)"', SOURCES["AISettingsView.swift"] + read("DeepSeek/DeepSeekViews.swift")))
for symbol in sorted(model_glyphs):
    if symbol in ai_seen:
        other = ai_seen[symbol]
        problems.append(f"AI 设置模型图标 {symbol} 与「{other[0]}」重复 ({other[1]})")
if "modelIconColor(index)" not in SOURCES["AISettingsView.swift"] or "modelIconColors" not in SOURCES["AISettingsView.swift"]:
    problems.append("AI 设置模型列表没有按条目换颜色")

# 1.3 Beta (38): 「灵动底栏图标」 tabs (system TabView; images rendered by UI/AnimatedTabIcons.swift).
tab_src = read("UI/AnimatedTabIcons.swift")
app_src = read("App/UXSApp.swift")
if TAB_ITEMS:
    # 1.3 Beta (39): frames come from the pre-rendered store; each label observes its own channel.
    if "TabBarIcons.played[key]" not in tab_src or "Image(uiImage: channel.image)" not in tab_src \
            or "AnimatedTabLabel(title: item.title, channel: tabIcons.channel(item.icon))" not in app_src:
        problems.append("the tab bar does not draw the tab icons as part icons")
    if "symbolEffect" in "".join(l for l in (tab_src + app_src).splitlines() if not l.strip().startswith("//")):
        problems.append("the tab icons use a symbol effect")
    for tid, title, key in TAB_ITEMS:
        rows.append(("底栏（灵动图标）", title, key, False, "UI/AnimatedTabIcons.swift · TabBarLayout.items"))

# ---------- every row has a choreography ----------
out = []
for page, title, symbol, badge, where in rows:
    if page == "底栏（灵动图标）":
        if symbol in TAB_ICONS:
            kind, choreo, gate = "part icon", TAB_ICONS[symbol], GATE_TAB
        else:
            kind, choreo, gate = "MISSING", "", GATE_TAB
            problems.append(f"{page} · {title}: {symbol} has no tab drawing")
    elif page == "课程封面":
        kind, choreo = "part icon", "6 cover icons (CourseCoverView)"
        gate = GATE_COVER
    elif symbol in PARTS:
        kind, choreo, gate = "part icon", PARTS[symbol], GATE
    elif symbol in CHOREO:
        # 1.2 (35): a whole-glyph clip only moves the glyph as one piece (a "shake") — not allowed any more.
        kind, choreo, gate = "transform-only shake", CHOREO[symbol], GATE
        problems.append(f"{page} · {title}: {symbol} is shake-only (no part drawing)")
    else:
        kind, choreo, gate = "MISSING", "", GATE
        problems.append(f"{page} · {title}: {symbol} has no choreography")
    out.append((page, title, symbol, kind, choreo, gate, where))

# ---------- no other symbol drawn as a row icon ----------
ACCESSORY = {"chevron.forward", "checkmark", "arrow.up.right", "chevron.down", "minus.circle", "plus.circle",
             "exclamationmark.bubble", "globe", "book.closed", "info.circle", "chevron.up.circle"}
PAGE_FILES = ["SettingsView.swift", "SettingsPages.swift", "FeatureSettings.swift", "AboutView.swift", "UsageGuideView.swift",
              "StudyOverviewView.swift", "ProgressTabView.swift", "AISettingsView.swift", "GlassPage.swift", "ThemePicker.swift"]
accessories = []
for f in PAGE_FILES:
    src = SOURCES[f]
    for m in re.finditer(r'Image\(systemName: ([^)]+)\)', src):
        arg = m.group(1).strip()
        line = src.count("\n", 0, m.start()) + 1
        lits = re.findall(r'"([^"]+)"', arg)
        if not lits or any(l not in ACCESSORY for l in lits):
            problems.append(f"UI/{f}:{line}: Image(systemName: {arg}) is not an allowed accessory glyph")
        else:
            accessories.append((f, line, ", ".join(lits)))

counts = {}
for r in out:
    counts[r[0]] = counts.get(r[0], 0) + 1
REQUIRED = ["设置（首页）", "账号", "运行", "AI", "动画", "实时活动", "欢迎区与外观", "隐私与数据", "关于", "关于 uXueScript", "使用说明",
            "进度（学习总览卡片）", "AI 设置（标签页）", "底栏（灵动图标）"]
for p in REQUIRED:
    if not counts.get(p):
        problems.append(f"no icon rows found on {p}")


def parts_of(symbol):
    if symbol.startswith("("):
        return "6 icons"
    names = PART_NAMES.get(symbol)
    return f"{len(names)}: " + "、".join(names) if names else "—"


def markdown():
    part_rows = sum(1 for r in out if r[3] == "part icon")
    shake_rows = sum(1 for r in out if r[3] == "transform-only shake")
    lines = ["# uXueScript iOS 1.3 Beta (37) — icon audit", "",
             "Generated by `ios/tools/icon_audit.py` from the Swift sources (not by hand). 1.2 (35): every row must be a",
             "part icon (own vector drawing, separately moving parts); a transform-only shake (whole glyph moved as one",
             "piece) fails CI.", "",
             f"Rows: **{len(out)}**; part icons: **{part_rows}**; transform-only shake: **{shake_rows}**; "
             f"rows that bypass the animated path or the gate: **{sum(1 for r in out if r[3] == 'MISSING')}**; problems: **{len(problems)}**.", "",
             f"Distinct part drawings in the library: **{len(PARTS)}**.", "",
             "## Count per page", "", "| Page | Icon rows |", "|---|---|"]
    for p in REQUIRED + [p for p in counts if p not in REQUIRED]:
        lines.append(f"| {p} | {counts.get(p, 0)} |")
    lines += ["", "## Every icon row", "", "| # | Page | Row | Symbol | Kind | Parts | Choreography | Gate path | Source |", "|---|---|---|---|---|---|---|---|---|"]
    for i, (page, title, symbol, kind, choreo, gate, where) in enumerate(out, 1):
        lines.append(f"| {i} | {page} | {title} | `{symbol}` | {kind} | {parts_of(symbol)} | {choreo} | {gate} | {where} |")
    lines += ["", "## Other SF Symbols in these pages (accessory glyphs, not row icons)", "", "| File | Line | Symbol |", "|---|---|---|"]
    for f, line, sym in accessories:
        lines.append(f"| UI/{f} | {line} | `{sym}` |")
    lines += ["", "## Problems", ""]
    lines += [f"- {p}" for p in problems] or ["- none"]
    return "\n".join(lines) + "\n"


def swift_catalog():
    def q(s):
        return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'
    body = ["// Generated by ios/tools/icon_audit.py from the Swift sources — do not edit by hand.",
            "// 1.2 (34): every icon row of the app (page, row, symbol, badge = SettingsIcon badge). 1.2 (35): every one is a part icon.",
            "", "enum IconRowCatalog {",
            "    struct Row { let page: String; let title: String; let symbol: String; let badge: Bool }",
            "    static let rows: [Row] = ["]
    for page, title, symbol, badge, where in rows:
        if page in ("课程封面", "底栏（灵动图标）"):
            continue
        body.append(f"        Row(page: {q(page)}, title: {q(title)}, symbol: {q(symbol)}, badge: {'true' if badge else 'false'}),")
    body += ["    ]", "}", ""]
    return "\n".join(body)


args = sys.argv[1:]
if "--markdown" in args:
    with open(args[args.index("--markdown") + 1], "w", encoding="utf-8") as fh:
        fh.write(markdown())
if "--swift" in args:
    with open(args[args.index("--swift") + 1], "w", encoding="utf-8") as fh:
        fh.write(swift_catalog())
if "--check" in args:
    try:
        current = open(CATALOG, encoding="utf-8").read()
    except OSError:
        current = ""
    if current != swift_catalog():
        problems.append("IconRows.generated.swift is stale (run ios/tools/icon_audit.py --swift ...)")
print(f"icon audit: {len(out)} rows ({sum(1 for r in out if r[3] == 'part icon')} part icons, "
      f"{sum(1 for r in out if r[3] == 'transform-only shake')} transform-only shake), {len(problems)} problems")
for p in REQUIRED:
    print(f"  {p}: {counts.get(p, 0)}")
for p in problems:
    print("PROBLEM:", p)
sys.exit(1 if problems else 0)
