// uXueScript iOS 1.2 Beta (29)：「无任务点标记的章节测验也作答」（默认关闭，上游 issue #72）的分发。
import { afterEach, describe, expect, it, vi } from "vitest";
import { config } from "@injected/chaoxing/runtime.js";
import { wait } from "@injected/utils/async.js";
import { handleTab } from "@injected/chaoxing/course/chapter/tasks.js";
import { handleVideo } from "@injected/chaoxing/course/chapter/tasks/video.js";
import {
  handleQuiz,
  handleUnmarkedQuiz,
} from "@injected/chaoxing/course/chapter/tasks/quiz.js";

vi.mock("@injected/chaoxing/course/chapter/tasks/video.js", () => ({
  handleVideo: vi.fn(),
}));
vi.mock("@injected/chaoxing/course/chapter/tasks/quiz.js", () => ({
  handleQuiz: vi.fn(),
  handleUnmarkedQuiz: vi.fn(),
}));
afterEach(() => {
  vi.restoreAllMocks();
  config.answerUnmarkedQuiz = false;
});

function setup(flag) {
  for (const handler of [handleVideo, handleQuiz, handleUnmarkedQuiz])
    vi.mocked(handler).mockReset().mockResolvedValue(undefined);
  Object.assign(config, {
    debugTaskTypes: [],
    hasBackend: true,
    switchingCd: null,
    lockSpeed: null,
    answerUnmarkedQuiz: flag,
  });
  vi.spyOn(console, "error").mockImplementation(() => {});
  vi.spyOn(wait, "elements").mockImplementation(
    async (_action, selector, root) =>
      Array.from(root.querySelectorAll(selector)),
  );
  vi.spyOn(wait, "element").mockImplementation(
    async (_action, selector, root) => root.querySelector(selector),
  );
  const originalObserve = MutationObserver.prototype.observe;
  vi.spyOn(MutationObserver.prototype, "observe").mockImplementation(
    function (target, options) {
      originalObserve.call(this, target, options);
      queueMicrotask(() =>
        /** @type {Element} */ (target).classList.add("ans-job-finished"),
      );
    },
  );
  const chapter = document.implementation.createHTMLDocument();
  const add = (kind, marked) => {
    const container = document.createElement("div");
    container.className = "ans-attach-ct";
    if (marked)
      container.appendChild(document.createElement("span")).className =
        "ans-job-icon";
    const iframe = document.createElement("iframe");
    Object.defineProperty(iframe, "contentDocument", {
      value: {
        location: {
          href: `https://example.com/ananas/modules/${kind}/index.html`,
        },
        body: { children: [{}] },
      },
    });
    container.appendChild(iframe);
    chapter.body.appendChild(container);
    return container;
  };
  return { chapter, add, run: () => handleTab(chapter) };
}

describe("unmarked chapter quizzes (default off)", () => {
  it("are left alone when the switch is off (unchanged behaviour)", async () => {
    const page = setup(false);
    page.add("work", true);
    page.add("work", false);
    await page.run();
    expect(handleQuiz).toHaveBeenCalledOnce();
    expect(handleUnmarkedQuiz).not.toHaveBeenCalled();
    expect(wait.elements).toHaveBeenCalledWith(
      null,
      ".ans-attach-ct:has(.ans-job-icon)",
      page.chapter,
      "",
    );
  });
  it("are answered once each after the marked task points when on", async () => {
    const page = setup(true);
    const order = [];
    vi.mocked(handleQuiz).mockImplementation(async () => {
      order.push("marked");
    });
    vi.mocked(handleUnmarkedQuiz).mockImplementation(async () => {
      order.push("unmarked");
    });
    page.add("work", true);
    page.add("work", false);
    page.add("video", false);
    page.add("work", false);
    await page.run();
    expect(order).toEqual(["marked", "unmarked", "unmarked"]);
    expect(handleVideo).not.toHaveBeenCalled();
  });
  it("a tab without task points is not an error when on", async () => {
    const page = setup(true);
    page.add("work", false);
    await page.run();
    expect(handleUnmarkedQuiz).toHaveBeenCalledOnce();
    expect(console.error).not.toHaveBeenCalled();
  });
  it("one failing unmarked quiz does not stop the next", async () => {
    const page = setup(true);
    vi.mocked(handleUnmarkedQuiz)
      .mockRejectedValueOnce(new Error("求解失败"))
      .mockResolvedValueOnce(undefined);
    page.add("work", false);
    page.add("work", false);
    await page.run();
    expect(handleUnmarkedQuiz).toHaveBeenCalledTimes(2);
  });
});
