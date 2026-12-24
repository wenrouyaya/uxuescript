// uXueScript iOS 1.3 Beta (39)「识别本页题目并作答」（课程工具栏手动按钮，随「其他任务点里的题也作答（实验）」出现）：
// 1.3 Beta (41): after filling, follows 「是否询问我提交」 — on = native review asks first; off = submit directly.
// 「是，提交」 submits now; 「否，我自己提交」 leaves the filled answers on the page. No screenshots; image URLs
// in the DOM are sent to the AI through the normal solver. Nothing here changes the web view / navigation.
import { config } from "@injected/chaoxing/runtime.js";
import { confirm } from "@injected/utils/backend.js";
import { answerPage } from "@injected/chaoxing/questions/page.js";
import { reviewBeforeSubmit } from "@injected/chaoxing/questions/review.js";
import {
  findFilledSubmitButton,
  probeQuestions,
  sameOriginDocs,
  submitFilledPage,
} from "@injected/chaoxing/course/chapter/tasks/other.js";

const RUNNING = "__uxsManualAnswerRunning";

/**
 * 本页所有能认出题目的文档（每份文档只取一种结构）。
 * @returns {import("@injected/chaoxing/course/chapter/tasks/other.js").Probe[]}
 */
const findAll = () => {
  /** @type {import("@injected/chaoxing/course/chapter/tasks/other.js").Probe[]} */
  const found = [];
  for (const doc of sameOriginDocs(document)) {
    const probe = probeQuestions(doc);
    if (probe && !found.some((each) => each.doc === probe.doc))
      found.push(probe);
  }
  return found;
};

export const main = async () => {
  const page = /** @type {Window & Record<string, unknown>} */ (window);
  if (page[RUNNING]) {
    console.warn("「识别本页题目并作答」正在进行，忽略重复点按");
    return;
  }
  page[RUNNING] = true;
  try {
    await config.loadFromBackend();
    if (!config.hasBackend) {
      await confirm("未检测到后端，无法自动答题。");
      return;
    }
    const found = findAll();
    if (!found.length) {
      console.info("「识别本页题目并作答」：本页没有识别到题目");
      await confirm(
        "本页没有识别到可作答的题目。\n\n如果题目是图片或画在画布上的，本软件暂时读不出来，请手动作答。",
        { title: "识别本页题目", confirmLabel: "知道了", cancelLabel: "关闭" },
      );
      return;
    }
    const total = found.reduce((sum, each) => sum + each.count, 0);
    console.info(`「识别本页题目并作答」：识别到 ${total} 道题，开始作答`);
    /** @type {string[]} */
    const skipped = [];
    let failed = "";
    for (const each of found) {
      try {
        skipped.push(...(await answerPage(each.doc, each.selectors, true)));
      } catch (error) {
        failed = error instanceof Error ? error.message : String(error);
        console.error("「识别本页题目并作答」作答失败", error);
      }
    }
    if (skipped.length || failed) {
      await confirm(
        [
          `识别到 ${total} 道题，已按本软件的答案填写${failed ? "（部分失败）" : ""}。`,
          "有题目未能作答，未自动提交，请逐题核对后自己提交。",
          skipped.length ? `需人工处理的题号：${skipped.join("、")}` : "",
          failed ? `失败原因：${failed}` : "",
        ]
          .filter(Boolean)
          .join("\n\n"),
        { title: "识别本页题目", confirmLabel: "知道了", cancelLabel: "关闭" },
      );
      return;
    }
    // 1.3 Beta (41): 与自动认题一样接上「是否询问我提交」。
    const approved = await reviewBeforeSubmit("本页题目");
    if (!approved) {
      await confirm("已填写的答案保留在页面上，请逐题核对后自行提交。", {
        title: "已保留答案",
        confirmLabel: "知道了",
        cancelLabel: "关闭",
      });
      return;
    }
    /** @type {HTMLElement[]} */
    const buttons = [];
    for (const each of found) {
      const button = findFilledSubmitButton(each.doc);
      if (button && !buttons.includes(button)) buttons.push(button);
    }
    const topButton = findFilledSubmitButton(document);
    if (topButton && !buttons.includes(topButton)) buttons.push(topButton);
    if (!buttons.length) {
      await confirm("题目已填写，但没找到提交按钮，请检查后自行提交。", {
        title: "已填写",
        confirmLabel: "知道了",
        cancelLabel: "关闭",
      });
      return;
    }
    for (const each of found) {
      const button = findFilledSubmitButton(each.doc);
      if (!button) continue;
      await submitFilledPage(each.doc, button);
    }
    if (topButton && !found.some((each) => findFilledSubmitButton(each.doc))) {
      await submitFilledPage(document, topButton);
    }
    await confirm("已填写并提交本页题目，请留意页面结果。", {
      title: "已提交",
      confirmLabel: "知道了",
      cancelLabel: "关闭",
    });
  } catch (error) {
    console.error("「识别本页题目并作答」失败", error);
  } finally {
    page[RUNNING] = false;
  }
};
