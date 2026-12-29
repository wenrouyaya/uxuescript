import { flushPromises } from "@vue/test-utils";
import { afterEach, expect, it, vi } from "vitest";
import { config } from "@injected/chaoxing/runtime.js";
import { wait } from "@injected/utils/async.js";
import { handleTab } from "@injected/chaoxing/course/chapter/tasks.js";
import { hasPendingReview } from "@injected/chaoxing/course/chapter/tasks/pending-review.js";
import { invoke } from "@injected/utils/backend.js";

const backend = vi.hoisted(() => ({
  invoke: vi.fn().mockResolvedValue(undefined),
  confirm: vi.fn(),
}));
vi.mock("@injected/utils/backend.js", () => backend);

afterEach(() => {
  vi.restoreAllMocks();
  backend.invoke.mockReset().mockResolvedValue(undefined);
});

function setup() {
  Object.assign(config, {
    debugTaskTypes: [],
    switchingCd: null,
    hasBackend: true,
  });
  const chapter = document.implementation.createHTMLDocument();
  const container = chapter.createElement("div");
  container.className = "ans-attach-ct";
  container.innerHTML = '<span class="ans-job-icon"></span><iframe></iframe>';
  chapter.body.append(container);
  const frame = container.querySelector("iframe");
  frame.src =
    "https://mooc1.chaoxing.com/ananas/modules/zt/classTask/index-pc.html";
  const link = document.createElement("a");
  link.href = "https://k.chaoxing.com/sg6356?enterType=chapterTask&ext=job";
  vi.spyOn(wait, "elements").mockResolvedValue([container]);
  vi.spyOn(wait, "element").mockImplementation(async (_action, selector) =>
    selector === "#classurl" ? link : frame,
  );
  const taskDoc = /** @type {Document} */ (
    /** @type {unknown} */ ({
      location: {
        href: "https://mooc1.chaoxing.com/ananas/modules/zt/classTask/index-pc.html",
      },
      defaultView: { frameElement: frame },
    })
  );
  vi.spyOn(wait, "iframeDoc").mockResolvedValue(taskDoc);
  return { chapter, container };
}

it("continues a task point when it explicitly shows 待批阅", async () => {
  const { chapter, container } = setup();
  const info = vi.spyOn(console, "info").mockImplementation(() => {});
  let finished = false;
  const run = handleTab(chapter).then(() => {
    finished = true;
  });
  await flushPromises();
  expect(finished).toBe(false);
  container.insertAdjacentHTML(
    "beforeend",
    '<span class="status">待批阅</span>',
  );
  await flushPromises();
  await run;
  expect(finished).toBe(true);
  expect(info).toHaveBeenCalledWith(expect.stringContaining("待批阅"));
});

it.each([
  "待批阅",
  "待教师批阅",
  "待老师批阅",
  "等待批阅",
  "等待教师批阅",
  "等待老师批阅",
  "待批改",
  "等待老师批改",
  "待评阅",
  "等待教师评阅",
  "批阅中",
  "教师批阅中",
  "老师批改中",
  "评阅中",
])("recognizes pending-review wording: %s", (text) => {
  expect(hasPendingReview({ innerText: text })).toBe(true);
});

it.each(["已批阅", "批阅完成", "无需批阅", "批改完成"])(
  "does not treat finished wording as pending: %s",
  (text) => {
    expect(hasPendingReview({ innerText: text })).toBe(false);
  },
);
