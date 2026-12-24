import { config } from "@injected/chaoxing/runtime.js";
import { confirm } from "@injected/utils/backend.js";
import { lastFilled } from "./page.js";

/**
 * uXueScript iOS 1.1「提交前复核」：开启后，任何自动提交（章节测验、作业）之前都先请用户确认。
 * 应用按标题「提交前复核」把这条确认显示成原生的复核页（列出本软件填好的答案），
 * 用户点「确认提交」才提交；点「暂不提交」则不提交，留给用户自己处理。
 */
export const REVIEW_TITLE = "提交前复核";

/**
 * @param {string} what 将要提交的内容，例如「章节测验」「作业」。
 * @param {{id: string, kind: string, content: string}[]} [filled]
 * @returns {string}
 */
export const reviewMessage = (what, filled = lastFilled) => {
  const lines = filled.map(
    ({ id, kind, content }) =>
      `${id}. ${kind}：${String(content).replace(/\s+/g, " ").slice(0, 60)}`,
  );
  return [
    `本软件已填好 ${filled.length} 道题，是否现在提交这份${what}？`,
    "选「是」由本软件提交；选「否」就停在页面，已填的答案保留，请逐题检查后自己提交：",
    "",
    ...lines,
  ].join("\n");
};

/**
 * 未开启「提交前复核」时直接返回 true；开启时等待用户在原生复核页里选择。
 * @param {string} what
 * @returns {Promise<boolean>}
 */
export const reviewBeforeSubmit = async (what) => {
  // uXueScript iOS 1.3 Beta (39)「是否询问我提交」：章节任务点（章节测验）不再询问，按原逻辑自动提交。
  if (!config.reviewBeforeSubmit || what === "章节测验") return true;
  const approved = await confirm(reviewMessage(what), {
    title: REVIEW_TITLE,
    confirmLabel: "是，提交",
    cancelLabel: "否，我自己提交",
    readSeconds: 0,
  });
  if (!approved) console.warn(`用户在提交前复核中选择暂不提交${what}`);
  return approved === true;
};
