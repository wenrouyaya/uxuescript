// uXueScript iOS 1.3 Beta (39)：「其他任务点里的题也作答（实验）」的题目识别、开关读取，以及「是否询问我提交」不问章节测验。
import { afterEach, describe, expect, it, vi } from "vitest";
import { config } from "@injected/chaoxing/runtime.js";
import {
  otherTasksEnabled,
  probeQuestions,
} from "@injected/chaoxing/course/chapter/tasks/other.js";
import { reviewBeforeSubmit } from "@injected/chaoxing/questions/review.js";

afterEach(() => {
  vi.restoreAllMocks();
  config.reviewBeforeSubmit = false;
  delete (/** @type {any} */ (window).__uxsFlags);
});

const page = (html) => {
  const doc = document.implementation.createHTMLDocument();
  doc.body.innerHTML = html;
  return doc;
};

describe("probeQuestions", () => {
  it("finds a chapter-quiz structure", () => {
    const doc = page(`<div class="singleQuesId"><div class="Zy_TItle"><i class="fl">1</i><div class="newZy_TItle">【单选题】</div><div class="fontLabel">1+1=?</div></div>
      <ul class="Zy_ulTop"><li><span class="num_option" data="A">A</span><a class="after">2</a></li><li><span class="num_option" data="B">B</span><a class="after">3</a></li></ul></div>`);
    const found = probeQuestions(doc);
    expect(found?.name).toBe("章节测验");
    expect(found?.count).toBe(1);
  });
  it("returns null for a page without questions", () => {
    expect(probeQuestions(page("<p>阅读材料</p>"))).toBeNull();
  });
});

describe("otherTasksEnabled", () => {
  it("is off when the app does not answer", async () => {
    vi.useFakeTimers();
    const result = otherTasksEnabled();
    await vi.advanceTimersByTimeAsync(3500);
    expect(await result).toBe(false);
    vi.useRealTimers();
  });
  it("reads the flag the app writes back", async () => {
    const result = otherTasksEnabled();
    /** @type {any} */ (window).__uxsFlags = { answerOtherTasks: true };
    expect(await result).toBe(true);
  });
});

describe("是否询问我提交", () => {
  it("never asks for chapter quizzes", async () => {
    config.reviewBeforeSubmit = true;
    expect(await reviewBeforeSubmit("章节测验")).toBe(true);
  });
});
