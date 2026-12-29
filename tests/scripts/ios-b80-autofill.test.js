// uXueScript iOS 1.7.4 (80)：单页填写不再上报「整次完成」，由调用方在任务结束时补发。
import { afterEach, expect, it, vi } from "vitest";
import singleHtml from "../fixtures/chaoxing/exam-single.html?raw";

const backend = vi.hoisted(() => ({ invoke: vi.fn() }));
vi.mock("@injected/utils/backend.js", () => backend);

import { config } from "@injected/chaoxing/runtime.js";
import { extractQuestion } from "@injected/chaoxing/questions/extract.js";
import { SELECTORS } from "@injected/chaoxing/selectors.js";
import {
  applyAnswers,
  finishAutoFill,
} from "@injected/chaoxing/questions/page.js";

afterEach(() => {
  vi.restoreAllMocks();
  document.body.innerHTML = "";
  config.switchingCd = null;
});

it("reports done=false for a page fill and done=true only when finishAutoFill runs", async () => {
  config.switchingCd = null;
  const calls = [];
  backend.invoke.mockImplementation(async (command, args) => {
    if (command === "plugin:log|log") calls.push(String(args.message));
    if (command === "options") return { switchingCd: null };
    return null;
  });
  document.body.innerHTML = singleHtml;
  for (const element of document.querySelectorAll("[onclick]"))
    element.removeAttribute("onclick");
  const node = document.querySelector(".questionLi.singleQuesId");
  const question = extractQuestion(node, SELECTORS.workExam);
  const folio = {
    entries: [{ type: "question", data: question }],
    font: null,
  };
  const anchors = new Map([
    [question.id, { node, selectors: SELECTORS.workExam }],
  ]);
  await applyAnswers(
    folio,
    anchors,
    [{ index: question.id, content: "A", explanation: "" }],
    false,
  );
  const read = () =>
    calls
      .filter((line) => line.startsWith("[uxs:autoFill] "))
      .map((line) => JSON.parse(line.slice("[uxs:autoFill] ".length)));
  const before = read();
  expect(before.length).toBeGreaterThan(0);
  expect(before.every((item) => item.done === false)).toBe(true);
  finishAutoFill();
  expect(read().at(-1)).toMatchObject({ filled: 1, total: 1, done: true });
});
