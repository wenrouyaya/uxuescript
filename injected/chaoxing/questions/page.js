import { cooldown } from "@injected/chaoxing/runtime.js";
import { wait } from "@injected/utils/async.js";
import { invoke } from "@injected/utils/backend.js";
import { classifyQuestion } from "./extract.js";
import { parseFolio, questions } from "./folio.js";
import { readContext } from "./context.js";
import { fillAnswer } from "./fill.js";
import { fillMatching } from "./matching.js";
import { QuestionType } from "./types.js";
import { checkAnswer } from "./validate.js";

/** 最近一次回填的答案（原题号），供「提交前复核」展示。 */
/** @type {{id: string, kind: string, content: string}[]} */
export const lastFilled = [];
/** 最近一次回填中未通过自查的题（题号：原因）。 */
/** @type {string[]} */
const lastRejected = [];

/** 最近一次填写进度，供多页 / 重试流程在真正结束时补发完成信号。 */
let lastAutoFill = { filled: 0, total: 0, skipped: 0 };

/**
 * 1.5 (57)：自动答题填写进度，只经日志通道回报给应用（不碰页面 UI、不发起网络请求）。
 * @param {number} filled @param {number} total @param {number} skipped @param {boolean} done
 */
const reportAutoFill = (filled, total, skipped, done) => {
  lastAutoFill = { filled, total, skipped };
  try {
    const internals =
      /** @type {Window & {__TAURI_INTERNALS__?: {metadata?: {currentWebview?: {label?: string}}}}} */ (
        window
      ).__TAURI_INTERNALS__;
    const webview = internals?.metadata?.currentWebview?.label ?? "";
    const message = JSON.stringify({
      type: "autoFill",
      filled,
      total,
      skipped,
      done,
      webview,
    });
    const sent = invoke?.("plugin:log|log", {
      level: 3,
      message: `[uxs:autoFill] ${message}`,
    });
    if (sent && typeof sent.catch === "function") sent.catch(() => {});
  } catch {
    // 进度只是显示用，出错就不报。
  }
};

/**
 * 1.7.4 (80)：整次自动答题真正结束时发完成信号；单页填写只更新题数。
 * @param {number} [filled] @param {number} [total] @param {number} [skipped]
 */
export const finishAutoFill = (
  filled = lastAutoFill.filled,
  total = lastAutoFill.total,
  skipped = lastAutoFill.skipped,
) => {
  if (total <= 0 && filled <= 0) return;
  reportAutoFill(filled, total, skipped, true);
};

/** @param {import("./folio.js").Entry[]} entries @returns {import("./folio.js").Entry[]} */
const supportedEntries = (entries) =>
  entries.flatMap(
    /** @returns {import("./folio.js").Entry[]} */ (entry) => {
      if (entry.type === "question") {
        return classifyQuestion(entry.data.kind) === QuestionType.Other
          ? []
          : [entry];
      }
      const children = supportedEntries(entry.data.entries);
      return children.length
        ? [{ type: "section", data: { ...entry.data, entries: children } }]
        : [];
    },
  );

/** @param {import("./folio.js").Folio} folio @param {boolean} allowPartial @returns {Promise<import("../../../src/services/cmds").AnswerItem[]>} */
export const solveFolio = async (folio, allowPartial) => {
  const entries = supportedEntries(folio.entries);
  return entries.length
    ? invoke("solve_questions", {
        payload: { ...folio, entries, origin: "page" },
        allowPartial,
      })
    : [];
};

/**
 * 按题号定位并填写答案。
 * @param {import("./folio.js").Folio} folio
 * @param {Map<string, import("./folio.js").Anchor>} anchors
 * @param {import("../../../src/services/cmds").AnswerItem[]} answers
 * @param {boolean} [reportDone=true] 是否在本次填写后立即上报整次完成
 * @returns {Promise<string[]>} 需人工处理的题号。
 */
export const applyAnswers = async (
  folio,
  anchors,
  answers,
  reportDone = true,
) => {
  const leaves = questions(folio.entries);
  const byNumber = new Map(answers.map((answer) => [answer.index, answer]));
  const skipped = [];
  /** @type {string[]} */
  const rejected = [];
  lastFilled.length = 0;
  for (const question of leaves) {
    const kind = classifyQuestion(question.kind);
    if (kind === QuestionType.Other) {
      skipped.push(`${question.id}（${question.kind}）`);
      continue;
    }
    const { node, selectors } = anchors.get(question.id);
    const answer = byNumber.get(question.id);
    if (!answer) {
      skipped.push(question.id);
      continue;
    }
    // uXueScript iOS 1.1：回填前自查（应用已用本页题号别名提问并重问过一次）；
    // 仍不合格的答案不填，记进日志并按需人工处理。
    const problem = checkAnswer(question, answer);
    if (problem) {
      console.warn(
        `题号 ${question.id} 的答案未通过自查，已跳过不填：${problem}`,
      );
      rejected.push(`${question.id}：${problem}`);
      skipped.push(`${question.id}（答案未通过自查）`);
      continue;
    }
    if (kind === QuestionType.Matching) {
      await cooldown();
      fillMatching(node, question.options, answer.content);
    } else await fillAnswer(node, answer.content, selectors);
    lastFilled.push({
      id: question.id,
      kind: question.kind,
      content: answer.content,
    });
    reportAutoFill(lastFilled.length, leaves.length, skipped.length, false);
  }
  lastRejected.length = 0;
  lastRejected.push(...rejected);
  if (reportDone)
    finishAutoFill(lastFilled.length, leaves.length, skipped.length);
  return skipped;
};

/**
 * 整页解析、求解与回填；保存由页面入口处理。
 * @param {Document|Element} root
 * @param {import("./folio.js").PageSelectors} selectors
 * @param {boolean} [allowPartial=false]
 * @param {boolean} [reportDone=true]
 */
export const answerPage = async (
  root,
  selectors,
  allowPartial = false,
  reportDone = true,
) => {
  await wait.elements(null, selectors.question, root);
  const { folio, anchors } = parseFolio(root, selectors);
  const doc =
    root.nodeType === 9 ? /** @type {Document} */ (root) : root.ownerDocument;
  folio.context = await readContext(doc);
  const skipped = await applyAnswers(
    folio,
    anchors,
    await solveFolio(folio, allowPartial),
    reportDone,
  );
  // 整页一道都没通过自查：当作求解失败，不保存、不提交。
  if (lastRejected.length && !lastFilled.length)
    throw new Error(`所有答案都未通过自查，未填写：${lastRejected.join("；")}`);
  return skipped;
};
