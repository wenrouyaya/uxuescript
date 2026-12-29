// uXueScript iOS 1.3 Beta (41)：考试自动交卷 / 是否提交、检测到题目先提示、手动识别填完接是否询问我提交。
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { config } from "@injected/chaoxing/runtime.js";

const backend = vi.hoisted(() => ({ invoke: vi.fn(), confirm: vi.fn() }));
const pageMock = vi.hoisted(() => ({
  answerPage: vi.fn(async () => []),
  finishAutoFill: vi.fn(),
  lastFilled: [],
}));
vi.mock("@injected/utils/backend.js", () => backend);
vi.mock("@injected/chaoxing/questions/page.js", () => ({
  answerPage: pageMock.answerPage,
  finishAutoFill: pageMock.finishAutoFill,
  lastFilled: pageMock.lastFilled,
}));

import {
  confirmExamSubmit,
  finishExamPaper,
  submitExamPaper,
} from "@injected/chaoxing/exam/submit.js";
import { handleOtherQuestions } from "@injected/chaoxing/course/chapter/tasks/other.js";
import { main as manualAnswer } from "@injected/chaoxing/manual-answer.js";

const quizHtml = (withButton = true) => `
  <div class="singleQuesId"><div class="Zy_TItle"><i class="fl">1</i><div class="newZy_TItle">【单选题】</div><div class="fontLabel">1+1=?</div></div>
  <ul class="Zy_ulTop"><li><span class="num_option" data="A">A</span><a class="after">2</a></li><li><span class="num_option" data="B">B</span><a class="after">3</a></li></ul></div>
  ${withButton ? '<a class="btnSubmit">提交</a>' : ""}
  <div id="workpop"><div id="popcontent">确认提交</div><a id="popok">确定</a></div>`;

const page = (html) => {
  const doc = document.implementation.createHTMLDocument();
  doc.body.innerHTML = html;
  return doc;
};

/** Simulate the app answering `[uxs:flags?]` with the requested page flags. */
const answerFlags = (flags) => {
  backend.invoke.mockImplementation(async (/** @type {string} */ command) => {
    if (command === "plugin:log|log") {
      /** @type {any} */ (window).__uxsFlags = flags;
      return;
    }
    if (command === "options")
      return { switchingCd: null, reviewBeforeSubmit: false };
    return [];
  });
};

beforeEach(() => {
  vi.stubGlobal(
    "submitForm",
    vi.fn((_save, _submit, callback) => callback()),
  );
  backend.confirm.mockResolvedValue(true);
  answerFlags({
    answerOtherTasks: true,
    autoSubmitExam: false,
    promptOnDetectedQuestions: true,
  });
  pageMock.answerPage.mockReset().mockResolvedValue([]);
  config.reviewBeforeSubmit = false;
});

afterEach(() => {
  delete (/** @type {any} */ (window).__uxsFlags);
  document.body.innerHTML = "";
  window.sessionStorage.clear();
  vi.unstubAllGlobals();
  vi.restoreAllMocks();
});

describe("考试自动交卷 / 是否提交", () => {
  it("default off asks 是否提交; yes calls submitForm(false, true) and reports submitted", async () => {
    await finishExamPaper({ skipped: [], autoSubmitExam: false });
    expect(backend.confirm.mock.calls[0][1]).toMatchObject({
      title: "是否提交",
      confirmLabel: "是，提交",
      cancelLabel: "否，我自己提交",
    });
    expect(globalThis.submitForm).toHaveBeenCalledExactlyOnceWith(
      false,
      true,
      expect.any(Function),
    );
    expect(backend.confirm.mock.calls.at(-1)[1]).toMatchObject({
      title: "考试已交卷",
    });
  });

  it("default off with no does not submit and leaves answers on the page", async () => {
    backend.confirm.mockImplementation(
      async (_message, options) => options?.title !== "是否提交",
    );
    await finishExamPaper({ skipped: [], autoSubmitExam: false });
    expect(globalThis.submitForm).not.toHaveBeenCalled();
    expect(backend.confirm.mock.calls.at(-1)[1]).toMatchObject({
      title: "已保留答案",
    });
  });

  it("on submits right away without asking 是否提交", async () => {
    await finishExamPaper({ skipped: [], autoSubmitExam: true });
    expect(globalThis.submitForm).toHaveBeenCalledExactlyOnceWith(
      false,
      true,
      expect.any(Function),
    );
    expect(
      backend.confirm.mock.calls.some(
        ([, options]) => options?.title === "是否提交",
      ),
    ).toBe(false);
    expect(backend.confirm.mock.calls.at(-1)[1]).toMatchObject({
      title: "考试已交卷",
    });
  });

  it("on does not auto-submit when some questions were skipped", async () => {
    await finishExamPaper({ skipped: ["3"], autoSubmitExam: true });
    expect(globalThis.submitForm).not.toHaveBeenCalled();
    expect(backend.confirm).toHaveBeenLastCalledWith(
      expect.stringContaining("未自动交卷"),
      { title: "考试答题已完成", confirmLabel: "知道了", cancelLabel: "关闭" },
    );
  });

  it("asks message includes skipped question numbers", async () => {
    const question = await confirmExamSubmit(["3（排序题）"]);
    expect(question).toBe(true);
    expect(backend.confirm).toHaveBeenCalledWith(
      expect.stringContaining("需人工处理的题号：3（排序题）"),
      expect.objectContaining({ title: "是否提交" }),
    );
  });

  it("falls back to clicking a 交卷 button and confirming the popup", async () => {
    vi.stubGlobal("submitForm", undefined);
    document.body.innerHTML = `
      <a id="examSubmitBtn">交卷</a>
      <div class="modal"><button class="ok">确定</button></div>`;
    const button = document.getElementById("examSubmitBtn");
    const ok = document.querySelector(".ok");
    button.addEventListener("click", () =>
      ok.setAttribute("data-clicked", "1"),
    );
    ok.addEventListener("click", () => {
      document.body.insertAdjacentHTML("beforeend", "<p>交卷成功</p>");
    });
    // findExamSubmitButton filters by text and visibility; the generic modal confirm button is clicked.
    expect(await submitExamPaper()).toBe(true);
    expect(ok.getAttribute("data-clicked")).toBe("1");
  });
});

describe("检测到题目先提示 / 其他任务点", () => {
  it("asks 检测到题目，是否开始作答？ and skip leaves the page untouched", async () => {
    backend.confirm.mockResolvedValue(false);
    const taskDoc = page(quizHtml());
    const result = await handleOtherQuestions(taskDoc, document.body);
    expect(result).toBe("skipped");
    expect(pageMock.answerPage).not.toHaveBeenCalled();
    expect(backend.confirm).toHaveBeenCalledWith(
      expect.stringContaining("检测到题目，是否开始作答？"),
      expect.objectContaining({ title: "检测到题目" }),
    );
  });

  it("off starts answering without the detection prompt, then submits after review switch off", async () => {
    answerFlags({
      answerOtherTasks: true,
      autoSubmitExam: false,
      promptOnDetectedQuestions: false,
    });
    document.body.innerHTML = quizHtml();
    const taskDoc = document;
    const result = await handleOtherQuestions(taskDoc, document.body);
    expect(backend.confirm).not.toHaveBeenCalledWith(
      expect.stringContaining("检测到题目，是否开始作答？"),
      expect.anything(),
    );
    expect(pageMock.answerPage).toHaveBeenCalledOnce();
    expect(document.getElementById("popok")).toBeTruthy();
    expect(result).toBe("submitted");
  });
});

describe("识别本页题目并作答", () => {
  it("asks 是否询问我提交 after filling and submits when approved", async () => {
    config.reviewBeforeSubmit = true;
    backend.invoke.mockImplementation(async (command) => {
      if (command === "plugin:log|log") {
        /** @type {any} */ (window).__uxsFlags = {
          answerOtherTasks: true,
          autoSubmitExam: false,
          promptOnDetectedQuestions: true,
        };
        return;
      }
      return { switchingCd: null, reviewBeforeSubmit: true };
    });
    document.body.innerHTML = quizHtml();
    await manualAnswer();
    expect(backend.confirm).toHaveBeenCalledWith(
      expect.stringContaining("本页题目"),
      expect.objectContaining({ title: "提交前复核" }),
    );
    expect(pageMock.answerPage).toHaveBeenCalledOnce();
    expect(backend.confirm.mock.calls.at(-1)[1]).toMatchObject({
      title: "已提交",
    });
  });
});
