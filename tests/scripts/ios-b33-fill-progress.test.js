// uXueScript iOS 1.2 (33)：作业逐题进度消息（实时活动「已答 n 题」）。
import { flushPromises } from "@vue/test-utils";
import { afterEach, describe, expect, it, vi } from "vitest";

const LABEL = "third-party-00000000-0000-4000-8000-000000000001";

function fixture(count) {
  document.body.innerHTML = `<form id="submitForm">${Array.from(
    { length: count },
    (_, i) => {
      const id = String(500000 + i);
      return `<div class="questionLi singleQuesId" data="${id}" typename="单选题">
      <h3 class="mark_name">${i + 1}. <span class="colorShallow">(单选题)</span>第 ${i + 1} 题题干？</h3>
      <div class="stem_answer">${["A", "B", "C", "D"]
        .map(
          (letter) =>
            `<div class="answerBg"><span class="num_option" data="${letter}">${letter}</span><div class="answer_p"><p>选项${letter}</p></div></div>`,
        )
        .join("")}</div>
      <input id="answer${id}" value="">
    </div>`;
    },
  ).join("")}</form><button id="submit">提交</button>`;
  for (const option of document.querySelectorAll(".answerBg")) {
    option.addEventListener("click", () => {
      const question = option.closest(".questionLi");
      const label = option.querySelector("span");
      question
        .querySelectorAll("span")
        .forEach((node) => node.classList.remove("check_answer"));
      label.classList.add("check_answer");
      question.querySelector("input").value = label.getAttribute("data");
    });
  }
}

/**
 * @param {{count: number, answers: {index: string, content: string}[], log?: "ok"|"reject"|"throw"}} options
 */
async function setup(options) {
  fixture(options.count);
  const saveWork = vi.fn((o) => o.success());
  /** @type {unknown[]} */
  const progress = [];
  const asyncInvoke = vi.fn(async (command, args) => {
    if (command === "options") return { switchingCd: null };
    if (command === "confirm") return true;
    if (command === "solve_questions") return options.answers;
    if (command === "plugin:log|log") {
      if (options.log === "reject") throw new Error("log unavailable");
      const text = String(args.message);
      if (text.startsWith("[uxs:fillProgress] "))
        progress.push(JSON.parse(text.slice("[uxs:fillProgress] ".length)));
      return null;
    }
    throw new Error(`Unexpected command: ${command}`);
  });
  const invoke =
    options.log === "throw"
      ? vi.fn((command, args) => {
          if (command === "plugin:log|log") throw new Error("bridge gone");
          return asyncInvoke(command, args);
        })
      : asyncInvoke;
  vi.resetModules();
  vi.stubGlobal("__TAURI_INTERNALS__", {
    invoke,
    metadata: { currentWebview: { label: LABEL } },
  });
  vi.stubGlobal("saveWork", saveWork);
  vi.spyOn(console, "info").mockImplementation(() => {});
  vi.spyOn(console, "warn").mockImplementation(() => {});
  vi.spyOn(console, "error").mockImplementation(() => {});
  const { main } = await import("@injected/chaoxing/work.js");
  const { lastFilled } = await import("@injected/chaoxing/questions/page.js");
  const run = main();
  return { run, invoke, saveWork, progress, lastFilled };
}

const answer = (index, content) => ({ index: String(index), content });

afterEach(() => {
  vi.restoreAllMocks();
  vi.unstubAllGlobals();
});

describe("homework fill progress (iOS 1.2 (33))", () => {
  it("posts one message per filled question, n counting up from 1 to the total", async () => {
    const page = await setup({
      count: 4,
      answers: [answer(1, "A"), answer(2, "B"), answer(3, "C"), answer(4, "D")],
    });
    await page.run;
    await flushPromises();
    expect(page.progress).toEqual(
      [1, 2, 3, 4].map((filled) => ({
        type: "fillProgress",
        filled,
        total: 4,
        webview: LABEL,
      })),
    );
    expect(page.saveWork).toHaveBeenCalledOnce();
  });

  it("does not count skipped, missing or self-check-failed questions", async () => {
    const page = await setup({
      count: 5,
      // 2: no answer (manual); 4: option Z does not exist (fails the self-check).
      answers: [answer(1, "A"), answer(3, "C"), answer(4, "Z"), answer(5, "B")],
    });
    await page.run;
    await flushPromises();
    expect(page.progress.map((m) => m.filled)).toEqual([1, 2, 3]);
    expect(page.progress.every((m) => m.total === 5)).toBe(true);
    expect(page.lastFilled.map((f) => f.id)).toEqual(["1", "3", "5"]);
    expect(
      /** @type {HTMLInputElement} */ (document.querySelector("#answer500004"))
        .value,
    ).toBe("B");
  });

  it("swallows a rejected log call: filling, saving and the final confirm go on", async () => {
    const page = await setup({
      count: 3,
      answers: [answer(1, "A"), answer(2, "B"), answer(3, "C")],
      log: "reject",
    });
    await page.run;
    await flushPromises();
    expect(page.progress).toEqual([]);
    expect(page.lastFilled).toHaveLength(3);
    expect(page.saveWork).toHaveBeenCalledOnce();
    expect(page.invoke).toHaveBeenLastCalledWith("confirm", {
      message: expect.stringContaining("答案已填写并暂存"),
    });
  });

  it("swallows a synchronous bridge error", async () => {
    const page = await setup({
      count: 2,
      answers: [answer(1, "D"), answer(2, "C")],
      log: "throw",
    });
    await page.run;
    await flushPromises();
    expect(page.lastFilled.map((f) => f.content)).toEqual(["D", "C"]);
    expect(
      /** @type {HTMLInputElement} */ (document.querySelector("#answer500001"))
        .value,
    ).toBe("C");
    expect(page.saveWork).toHaveBeenCalledOnce();
  });

  it("restores the list's own push after the page is filled", async () => {
    const page = await setup({ count: 1, answers: [answer(1, "A")] });
    await page.run;
    expect(Object.prototype.hasOwnProperty.call(page.lastFilled, "push")).toBe(
      false,
    );
    expect(page.lastFilled.push).toBe(Array.prototype.push);
  });
});
