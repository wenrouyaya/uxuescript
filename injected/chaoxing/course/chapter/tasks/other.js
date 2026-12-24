// uXueScript iOS 1.3 Beta (39)「其他任务点里的题也作答（实验）」（默认关闭）：
// 任务点按 URL 归为 "Other"（不是视频/音频/文档/测验/课堂/讨论）时，先在它的文档里找超星的题目结构；
// 认得出题目就按章节测验同样的方式作答并提交，认不出就照旧跳过并记日志。
// 另有「识别本页题目并作答」手动按钮（injected/chaoxing/manual-answer.js）复用同一套识别。
import { cooldown } from "@injected/chaoxing/runtime.js";
import { wait, assert } from "@injected/utils/async.js";
import { invoke } from "@injected/utils/backend.js";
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
  const page = /** @type {Window & {__uxsFlags?: {answerOtherTasks?: boolean}}} */ (
    window
  );
  page.__uxsFlags = undefined;
  try {
    const sent = invoke?.("plugin:log|log", {
      level: 3,
      message: "[uxs:flags?] 读取「其他任务点里的题也作答」开关",
    });
    if (sent && typeof sent.catch === "function") sent.catch(() => {});
  } catch {
    return false;
  }
  const flags = await wait.until(() => page.__uxsFlags ?? null, 3000, 100);
  return flags?.answerOtherTasks === true;
};

/**
 * 在文档及上层窗口里找超星的提交确认弹窗并点确定（与章节测验同一个弹窗）。
 * @param {Document} doc
 * @returns {boolean}
 */
const clickConfirm = (doc) => {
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
 * 处理 "Other" 任务点：认出题目就作答并提交，否则返回 "none"（调用方照旧跳过）。
 * @param {Document} taskDoc 任务点文档。
 * @param {Element} container 任务点外层容器。
 * @returns {Promise<"none" | "quiz" | "submitted" | "filled">}
 */
export const handleOtherQuestions = async (taskDoc, container) => {
  const found = await wait.until(() => probeQuestions(taskDoc), 8000, 500);
  if (!found) return "none";
  console.info(
    `「其他」类型任务点里识别到 ${found.count} 道题（${found.name}结构），开始作答`,
  );
  // 文档里套着标准测验框架时，直接走章节测验的完整流程（含未及格重试和完成等待）。
  if (taskDoc.querySelector(SELECTORS.quiz.frameContentId)) {
    await handleQuiz(taskDoc, container);
    return "quiz";
  }
  const skipped = await answerPage(found.doc, found.selectors, false);
  assert(
    skipped.length === 0,
    `存在未作答的题目（未支持题型、答案未通过自查或图片无法读取），停止提交：${skipped.join("、")}`,
  );
  const button = /** @type {HTMLElement | null} */ (
    found.doc.querySelector(
      `${SELECTORS.quiz.btnSubmitClass}, ${SELECTORS.workExam.submit.button}`,
    )
  );
  if (!button) {
    console.warn("题目已填写，但没找到提交按钮，请手动检查并提交");
    return "filled";
  }
  await cooldown();
  button.click();
  await wait.until(() => clickConfirm(found.doc), 10000, 250);
  console.info("「其他」类型任务点的题目已提交");
  return "submitted";
};
