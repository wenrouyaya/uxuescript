// uXueScript iOS 1.3 Beta (39)「其他任务点里的题也作答（实验）」（默认关闭）：
// 任务点按 URL 归为 "Other"（不是视频/音频/文档/测验/课堂/讨论）时，先在它的文档里找超星的题目结构；
// 认得出题目就按章节测验同样的方式作答并提交，认不出就照旧跳过并记日志。
// 另有「识别本页题目并作答」手动按钮（injected/chaoxing/manual-answer.js）复用同一套识别。
import { cooldown } from "@injected/chaoxing/runtime.js";
import { wait } from "@injected/utils/async.js";
import { confirm } from "@injected/utils/backend.js";
import { readPageFlags, readPageSwitches } from "@injected/chaoxing/page-flags.js";
import { reviewBeforeSubmit } from "@injected/chaoxing/questions/review.js";
import { answerPage } from "@injected/chaoxing/questions/page.js";
import { parseFolio, questions } from "@injected/chaoxing/questions/folio.js";
import { classifyQuestion } from "@injected/chaoxing/questions/extract.js";
import { QuestionType } from "@injected/chaoxing/questions/types.js";
import { SELECTORS } from "@injected/chaoxing/selectors.js";
import { handleQuiz } from "@injected/chaoxing/course/chapter/tasks/quiz.js";

/** 依次尝试的题目结构：章节测验、作业/考试（逐题）、考试整卷预览。 */
const STRUCTURES = /** @type {const} */ ([
  ["章节测验", SELECTORS.quiz],
  ["作业", SELECTORS.workExam],
  ["考试预览", SELECTORS.examPreview],
]);

/**
 * 文档本身及其同源嵌套框架（最多 4 层）。
 * @param {Document | null | undefined} doc
 * @param {number} [depth=0]
 * @param {Document[]} [out=[]]
 * @returns {Document[]}
 */
export const sameOriginDocs = (doc, depth = 0, out = []) => {
  if (!doc || depth > 4 || out.includes(doc)) return out;
  out.push(doc);
  let frames = [];
  try {
    frames = Array.from(doc.querySelectorAll("iframe"));
  } catch {
    return out;
  }
  for (const frame of frames) {
    try {
      const child = frame.contentDocument;
      if (child?.body) sameOriginDocs(child, depth + 1, out);
    } catch {
      // 跨域框架读不到，跳过。
    }
  }
  return out;
};

/**
 * @typedef {{doc: Document, name: string, selectors: any, count: number}} Probe
 */

/**
 * 在文档及其同源框架里找第一份能认出题目的结构。
 * @param {Document | null | undefined} root
 * @returns {Probe | null}
 */
export const probeQuestions = (root) => {
  for (const doc of sameOriginDocs(root)) {
    for (const [name, selectors] of STRUCTURES) {
      let present = false;
      try {
        present = !!doc.querySelector(selectors.question);
      } catch {
        present = false;
      }
      if (!present) continue;
      try {
        const { folio } = parseFolio(doc, selectors);
        const count = questions(folio.entries).filter(
          (question) => classifyQuestion(question.kind) !== QuestionType.Other,
        ).length;
        if (count > 0) return { doc, name, selectors, count };
      } catch (error) {
        console.debug(`按「${name}」结构解析题目失败`, error);
      }
    }
  }
  return null;
};

/**
 * 读取应用下发的开关：通过日志通道请求，应用把 `window.__uxsFlags` 写回本页（不经网页层配置）。
 * 3 秒内没有回音按关闭处理。
 * @returns {Promise<boolean>}
 */
export const otherTasksEnabled = async () => {
  const flags = await readPageFlags();
  return flags.answerOtherTasks === true;
};

/**
 * 在文档及上层窗口里找超星的提交确认弹窗并点确定（与章节测验同一个弹窗）。
 * @param {Document} doc
 * @returns {boolean}
 */
export const clickConfirm = (doc) => {
  /** @type {Document[]} */
  const docs = [];
  try {
    docs.push(...sameOriginDocs(window.top?.document ?? document));
  } catch {
    docs.push(...sameOriginDocs(document));
  }
  if (!docs.includes(doc)) docs.push(doc);
  for (const each of docs) {
    const modal = /** @type {HTMLElement | null} */ (
      each.querySelector(SELECTORS.quiz.modalId)
    );
    if (!modal) continue;
    const view = each.defaultView ?? window;
    if (view.getComputedStyle(modal).display === "none") continue;
    if (
      modal
        .querySelector(SELECTORS.quiz.modalContentId)
        ?.textContent?.includes("未达到及格线")
    )
      continue;
    const ok = /** @type {HTMLElement | null} */ (
      modal.querySelector(SELECTORS.quiz.modalOkBtnId)
    );
    if (!ok) continue;
    ok.click();
    return true;
  }
  return false;
};

/**
 * 点击一份已填好页面的提交按钮并在出现确认弹窗时点确定。
 * @param {Document} doc 包含提交按钮的文档。
 * @param {HTMLElement | null} [provided] 已找到的提交按钮（可选）。
 * @returns {Promise<"submitted" | "missing">}
 */
export const findFilledSubmitButton = (doc) => {
  const known = /** @type {HTMLElement | null} */ (
    doc.querySelector(
      `${SELECTORS.quiz.btnSubmitClass}, ${SELECTORS.workExam.submit.button}`,
    )
  );
  if (known) return known;
  // 兼容其他题目页常见的文字提交按钮；只认可见、文字明确、且不在确认弹窗里的按钮。
  const candidates = /** @type {HTMLElement[]} */ (
    Array.from(doc.querySelectorAll("a, button, input[type='button'], input[type='submit']"))
  );
  return (
    candidates.find((el) => {
      if (!/^(提交|提交试卷|交卷|确定提交)$/.test((el.textContent || "").trim()))
        return false;
      if (el.closest(SELECTORS.quiz.modalId)) return false;
      const view = doc.defaultView ?? window;
      const style = view.getComputedStyle(el);
      return style.display !== "none" && style.visibility !== "hidden";
    }) ?? null
  );
};

export const submitFilledPage = async (doc, provided = null) => {
  const button = provided ?? findFilledSubmitButton(doc);
  if (!button) return "missing";
  await cooldown();
  button.click();
  const confirmed = await wait.until(
    () => clickConfirm(doc),
    10000,
    250,
  );
  if (!confirmed)
    console.warn("未等到提交确认弹窗，可能已直接提交成功，请检查页面状态");
  return "submitted";
};

/**
 * 处理 "Other" 任务点：认出题目后先询问（可由「检测到题目先提示」关闭），再作答；
 * 按「是否询问我提交」决定是否直接提交，填完保留答案。认不出返回 "none"。
 * @param {Document} taskDoc 任务点文档。
 * @param {Element} container 任务点外层容器。
 * @returns {Promise<"none" | "skipped" | "quiz" | "submitted" | "filled">}
 */
export const handleOtherQuestions = async (taskDoc, container) => {
  const found = await wait.until(() => probeQuestions(taskDoc), 8000, 500);
  if (!found) return "none";
  const switches = await readPageSwitches();
  if (switches.promptOnDetectedQuestions) {
    const start = await confirm(
      `检测到题目，是否开始作答？\n\n识别到 ${found.count} 道题（${found.name}结构）。`,
      { title: "检测到题目", confirmLabel: "开始作答", cancelLabel: "跳过" },
    );
    if (!start) {
      console.info("用户选择跳过检测到的题目");
      return "skipped";
    }
  }
  console.info(
    `「其他」类型任务点里识别到 ${found.count} 道题（${found.name}结构），开始作答`,
  );
  // 文档里套着标准测验框架时，直接走章节测验的完整流程（含未及格重试和完成等待）。
  if (taskDoc.querySelector(SELECTORS.quiz.frameContentId)) {
    await handleQuiz(taskDoc, container);
    return "quiz";
  }
  const skipped = await answerPage(found.doc, found.selectors, false);
  if (skipped.length) {
    console.warn(
      `存在未作答的题目，停止提交：${skipped.join("、")}`,
    );
    await confirm(
      `已填写本页能作答的题目，以下题目需要人工处理，未自动提交：${skipped.join("、")}`,
      { title: "题目未全部作答", confirmLabel: "知道了", cancelLabel: "关闭" },
    );
    return "filled";
  }
  const approved = await reviewBeforeSubmit("本页题目");
  if (!approved) {
    await confirm("已填写的答案保留在页面上，请逐题核对后自行提交。", {
      title: "已保留答案",
      confirmLabel: "知道了",
      cancelLabel: "关闭",
    });
    return "filled";
  }
  const result = await submitFilledPage(found.doc);
  if (result === "missing") {
    console.warn("题目已填写，但没找到提交按钮，请手动检查并提交");
    await confirm("题目已填写，但没找到提交按钮，请检查后自行提交。", {
      title: "已填写",
      confirmLabel: "知道了",
      cancelLabel: "关闭",
    });
    return "filled";
  }
  console.info("「其他」类型任务点的题目已提交");
  return "submitted";
};
