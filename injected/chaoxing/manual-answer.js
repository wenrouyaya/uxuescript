// uXueScript iOS 1.3 Beta (39)「识别本页题目并作答」（课程工具栏手动按钮，随「其他任务点里的题也作答（实验）」出现）：
// 1.4.5 (55): 进度交给原生悬浮层（manual_answer_status），不再往网页注入任何 UI。识别/思考/填写阶段由原生
// 状态条展示；全部填写完只回报结果，不自动弹提交确认，由应用切回课程页并询问是否提交。
// 「是，提交」 submits now; 「否，我自己提交」 leaves the filled answers on the page. No screenshots; image URLs
// in the DOM are sent to the AI through the normal solver. Nothing here changes the web view / navigation.
import { config } from "@injected/chaoxing/runtime.js";
import { confirm, invoke } from "@injected/utils/backend.js";
import { answerPage, lastFilled } from "@injected/chaoxing/questions/page.js";
import { reviewBeforeSubmit } from "@injected/chaoxing/questions/review.js";
import {
  findFilledSubmitButton,
  probeQuestions,
  sameOriginDocs,
  submitFilledPage,
} from "@injected/chaoxing/course/chapter/tasks/other.js";

const RUNNING = "__uxsManualAnswerRunning";
const page = /** @type {Window & Record<string, unknown>} */ (window);
const token = () => String(page.__uxsManualAnswerToken || "");

/**
 * 把当前阶段回报给原生状态条；没有后端时静默忽略。
 * @param {string} event
 * @param {Record<string, unknown>} [extra]
 */
const report = async (event, extra = {}) => {
  if (!invoke) return;
  try {
    await invoke("manual_answer_status", { token: token(), event, ...extra });
  } catch (error) {
    console.warn("「识别本页题目并作答」状态回报失败", error);
  }
};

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
  if (page[RUNNING]) {
    console.warn("「识别本页题目并作答」正在进行，忽略重复点按");
    return;
  }
  page[RUNNING] = true;
  page.__uxsManualAnswerSubmit = null;
  try {
    await config.loadFromBackend();
    if (!config.hasBackend) {
      await report("failed", { message: "未检测到后端，无法自动答题。" });
      await confirm("未检测到后端，无法自动答题。");
      return;
    }
    const found = findAll();
    if (!found.length) {
      await report("no_questions");
      console.info("「识别本页题目并作答」：本页没有识别到题目");
      await confirm(
        "本页没有识别到可作答的题目。\n\n如果题目是图片或画在画布上的，本软件暂时读不出来，请手动作答。",
        { title: "识别本页题目", confirmLabel: "知道了", cancelLabel: "关闭" },
      );
      return;
    }
    const total = found.reduce((sum, each) => sum + each.count, 0);
    console.info(`「识别本页题目并作答」：识别到 ${total} 道题，开始作答`);
    await report("identified", { total });
    /** @type {string[]} */
    const skipped = [];
    /** @type {string[]} */
    const failedParts = [];
    let filledCount = 0;
    for (const each of found) {
      try {
        skipped.push(...(await answerPage(each.doc, each.selectors, true)));
        filledCount += lastFilled.length;
      } catch (error) {
        const message = error instanceof Error ? error.message : String(error);
        failedParts.push(message);
        console.error("「识别本页题目并作答」作答失败", error);
      }
    }
    const failed = failedParts.join("；");
    if (!filledCount && !skipped.length && failed) {
      await report("failed", { message: failed });
      return;
    }
    if (skipped.length || failed) {
      await report("partial", { total, filled: filledCount, skipped, failed });
      return;
    }
    await report("filling", { total, filled: filledCount });
    // 1.4.5 (55): 不在这里弹提交确认；由原生切回课程页并显示「是否提交」。
    // 点原生「提交」后调用此函数，沿用「是否询问我提交」的复核页/直接提交。
    page.__uxsManualAnswerSubmit = async () => {
      if (page.__uxsManualAnswerSubmitting) return;
      page.__uxsManualAnswerSubmitting = true;
      try {
        await config.loadFromBackend();
        const approved = await reviewBeforeSubmit("本页题目");
        if (!approved) {
          await confirm("已填写的答案保留在页面上，请逐题核对后自行提交。", {
            title: "已保留答案",
            confirmLabel: "知道了",
            cancelLabel: "关闭",
          });
          await report("completed", { total, filled: filledCount });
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
          await report("completed", { total, filled: filledCount });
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
        const message = error instanceof Error ? error.message : String(error);
        console.error("「识别本页题目并作答」提交失败", error);
        await report("failed", { message: `提交时遇到问题：${message}` });
      } finally {
        page.__uxsManualAnswerSubmitting = false;
      }
    };
    await report("completed", { total, filled: filledCount });
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    console.error("「识别本页题目并作答」失败", error);
    await report("failed", { message });
  } finally {
    page[RUNNING] = false;
  }
};
