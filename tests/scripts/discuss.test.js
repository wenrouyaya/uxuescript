import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { config } from "@injected/chaoxing/runtime.js";
import { wait } from "@injected/utils/async.js";
import { invoke } from "@injected/utils/backend.js";
import {
  DISCUSS_MARKER,
  REPLIED_KEY,
  handleDiscuss,
  runDiscussPage,
  shortReply,
  isDiscussionUrl,
} from "@injected/chaoxing/course/chapter/tasks/discuss.js";
import { handleTab } from "@injected/chaoxing/course/chapter/tasks.js";

const backend = vi.hoisted(() => ({
  invoke: vi.fn(),
  confirm: vi.fn(),
}));
vi.mock("@injected/utils/backend.js", () => backend);

const TOPIC =
  "https://groupweb.chaoxing.com/course/topic/v3/bbs/abc/def/replysList";

/** 章节里的讨论卡片（insertbbs → #frame_content 的文档）。 */
function cardDoc({ finished = false, data = TOPIC } = {}) {
  const doc = document.implementation.createHTMLDocument("card");
  doc.body.innerHTML = `
    <input type="hidden" id="isFinished" value="${finished}">
    <div id="topicMainDiv" class="PublicCardBox" data="${data}" onclick="openTopicUrl()">话题：谈谈你的看法</div>`;
  Object.defineProperty(doc, "URL", {
    value: "https://mooc1.chaoxing.com/mooc-ans/bbscircle/chapter?x=1",
  });
  return doc;
}

/** groupweb 话题页。 */
function topicPage(replies = []) {
  window.history.replaceState(
    null,
    "",
    `/course/topic/v3/bbs/abc/def/replysList#${DISCUSS_MARKER}`,
  );
  document.body.innerHTML = `
    <div class="topicDetail_title">如何理解终身学习？</div>
    <div class="topicDetail_detail">请结合自身经历谈谈。</div>
    <div class="topicDetail_replyList">${replies
      .map(
        (reply) => `<div class="topicDetail_replyItem"><div class="topicReply_right">
          <div class="replyContent">${reply.text}</div>${reply.own ? '<a href="javascript:;" class="delReply">删除</a>' : '<a href="javascript:;">回复</a>'}
        </div></div>`,
      )
      .join("")}</div>
    <div class="textareawrap"><textarea placeholder="回复话题"></textarea></div>
    <a class="addReply">发表</a>`;
  const button = document.querySelector(".addReply");
  const clicked = vi.fn(() => {
    const text = document.querySelector("textarea").value;
    const item = document.createElement("div");
    item.className = "topicDetail_replyItem";
    item.innerHTML = `<div class="topicReply_right"><div class="replyContent">${text}</div><a class="delReply">删除</a></div>`;
    document.querySelector(".topicDetail_replyList").prepend(item);
  });
  button.addEventListener("click", clicked);
  return { clicked };
}

beforeEach(() => {
  backend.invoke.mockReset();
  backend.invoke.mockImplementation(async (command) => {
    if (command === "options") return { autoDiscuss: true };
    return undefined;
  });
  window.localStorage.clear();
  vi.spyOn(console, "info").mockImplementation(() => {});
  vi.spyOn(console, "warn").mockImplementation(() => {});
  vi.spyOn(console, "error").mockImplementation(() => {});
});

afterEach(() => {
  vi.restoreAllMocks();
  document.body.innerHTML = "";
  config.autoDiscuss = false;
});

describe("章节里的讨论任务点", () => {
  it("opens the topic page with the marker through navigate_to_task", async () => {
    const card = cardDoc();
    const taskDoc = document.implementation.createHTMLDocument("task");
    vi.spyOn(wait, "iframeDoc").mockResolvedValue(card);
    backend.invoke.mockImplementation(async (command) =>
      command === "take_completed_task" ? false : undefined,
    );
    await expect(handleDiscuss(taskDoc)).resolves.toBe(true);
    expect(invoke).toHaveBeenCalledWith("navigate_to_task", {
      url: `${TOPIC}#${DISCUSS_MARKER}`,
    });
  });

  it("does not open the topic again once it came back from it", async () => {
    vi.spyOn(wait, "iframeDoc").mockResolvedValue(cardDoc());
    backend.invoke.mockImplementation(async (command) =>
      command === "take_completed_task" ? true : undefined,
    );
    await expect(
      handleDiscuss(document.implementation.createHTMLDocument()),
    ).resolves.toBe(false);
    expect(invoke).not.toHaveBeenCalledWith(
      "navigate_to_task",
      expect.anything(),
    );
  });

  it("skips a finished discussion without opening anything", async () => {
    vi.spyOn(wait, "iframeDoc").mockResolvedValue(cardDoc({ finished: true }));
    await expect(
      handleDiscuss(document.implementation.createHTMLDocument()),
    ).resolves.toBe(false);
    expect(invoke).not.toHaveBeenCalled();
  });

  it("refuses a topic address outside 学习通", async () => {
    vi.spyOn(wait, "iframeDoc").mockResolvedValue(
      cardDoc({ data: "https://example.com/topic" }),
    );
    await expect(
      handleDiscuss(document.implementation.createHTMLDocument()),
    ).rejects.toThrow("讨论地址不是学习通的话题页");
    expect(invoke).not.toHaveBeenCalledWith(
      "navigate_to_task",
      expect.anything(),
    );
  });

  it("accepts groupweb and same-origin bbscircle pages only", () => {
    const card = "https://mooc1.chaoxing.com/mooc-ans/bbscircle/chapter";
    expect(isDiscussionUrl(new URL(TOPIC), card)).toBe(true);
    expect(
      isDiscussionUrl(
        new URL("https://mooc1.chaoxing.com/mooc-ans/bbscircle/topic?id=1"),
        card,
      ),
    ).toBe(true);
    expect(
      isDiscussionUrl(new URL("https://mooc1.chaoxing.com/other"), card),
    ).toBe(false);
    expect(isDiscussionUrl(new URL("javascript:alert(1)"), card)).toBe(false);
  });

  it("skips a discussion task point when the toggle is off (default)", async () => {
    Object.assign(config, {
      debugTaskTypes: [],
      switchingCd: null,
      hasBackend: true,
      autoDiscuss: false,
    });
    const chapter = document.implementation.createHTMLDocument();
    const container = chapter.createElement("div");
    container.className = "ans-attach-ct";
    container.innerHTML = '<span class="ans-job-icon"></span><iframe></iframe>';
    chapter.body.append(container);
    vi.spyOn(wait, "elements").mockResolvedValue([container]);
    vi.spyOn(wait, "element").mockResolvedValue(
      container.querySelector("iframe"),
    );
    vi.spyOn(wait, "iframeDoc").mockResolvedValue(
      /** @type {Document} */ (
        /** @type {unknown} */ ({
          location: {
            href: "https://mooc1.chaoxing.com/ananas/modules/insertbbs/index.html?v=1",
          },
        })
      ),
    );
    backend.invoke.mockResolvedValue(undefined);
    await handleTab(chapter);
    expect(invoke).not.toHaveBeenCalledWith(
      "navigate_to_task",
      expect.anything(),
    );
    expect(console.info).toHaveBeenCalledWith(
      expect.stringContaining("「讨论任务点自动回帖」未开启"),
    );
  });
});

describe("话题页自动回帖", () => {
  it("copies the most recent existing reply verbatim and posts it", async () => {
    const { clicked } = topicPage([
      { text: "最近的一条回复：学习永无止境。" },
      { text: "更早的回复" },
    ]);
    await expect(runDiscussPage(window)).resolves.toBe("replied");
    expect(clicked).toHaveBeenCalledOnce();
    expect(document.querySelector(".topicDetail_replyItem .replyContent").textContent).toBe(
      "最近的一条回复：学习永无止境。",
    );
    expect(invoke).not.toHaveBeenCalledWith("solve_questions", expect.anything());
    expect(invoke).toHaveBeenLastCalledWith("return_from_task");
    expect(
      window.localStorage.getItem(REPLIED_KEY + window.location.pathname),
    ).toBeTruthy();
  });

  it("asks the configured AI for a short answer when nobody has replied", async () => {
    const { clicked } = topicPage([]);
    backend.invoke.mockImplementation(async (command) => {
      if (command === "options") return { autoDiscuss: true };
      if (command === "solve_questions")
        return [
          {
            index: "1",
            explanation: "",
            content: "  终身学习让人跟上变化，\n我会每天抽时间阅读。 ",
          },
        ];
      return undefined;
    });
    await expect(runDiscussPage(window)).resolves.toBe("replied");
    const call = backend.invoke.mock.calls.find(
      ([command]) => command === "solve_questions",
    );
    expect(call[1].payload.entries[0].data).toMatchObject({
      kind: "简答题",
      options: [],
    });
    expect(call[1].payload.entries[0].data.stem).toContain("如何理解终身学习？");
    expect(call[1].payload.entries[0].data.stem).toContain("简洁");
    expect(clicked).toHaveBeenCalledOnce();
    expect(document.querySelector("textarea").value).toBe(
      "终身学习让人跟上变化， 我会每天抽时间阅读。",
    );
    expect(invoke).toHaveBeenLastCalledWith("return_from_task");
  }, 15000);

  it("skips a topic it already replied to (own reply on the page)", async () => {
    const { clicked } = topicPage([
      { text: "别人的回复" },
      { text: "我之前的回复", own: true },
    ]);
    await expect(runDiscussPage(window)).resolves.toBe("skipped");
    expect(clicked).not.toHaveBeenCalled();
    expect(invoke).toHaveBeenLastCalledWith("return_from_task");
  });

  it("skips a topic recorded as replied on this device", async () => {
    const { clicked } = topicPage([{ text: "别人的回复" }]);
    window.localStorage.setItem(REPLIED_KEY + window.location.pathname, "1");
    await expect(runDiscussPage(window)).resolves.toBe("skipped");
    expect(clicked).not.toHaveBeenCalled();
  });

  it("does nothing on pages it did not open", async () => {
    topicPage([{ text: "别人的回复" }]);
    window.history.replaceState(null, "", "/course/topic/v3/bbs/abc/def/replysList");
    await expect(runDiscussPage(window)).resolves.toBe("ignored");
    expect(invoke).not.toHaveBeenCalled();
  });

  it("does not post when the toggle is off, and still returns to the chapter", async () => {
    const { clicked } = topicPage([{ text: "别人的回复" }]);
    backend.invoke.mockImplementation(async (command) =>
      command === "options" ? { autoDiscuss: false } : undefined,
    );
    await expect(runDiscussPage(window)).resolves.toBe("failed");
    expect(clicked).not.toHaveBeenCalled();
    expect(invoke).toHaveBeenLastCalledWith("return_from_task");
  });

  it("keeps AI replies short", () => {
    const long = "这是一句话。".repeat(40);
    const reply = shortReply(long);
    expect(reply.length).toBeLessThanOrEqual(120);
    expect(reply.endsWith("。")).toBe(true);
  });
});
