import { config } from "@injected/chaoxing/runtime.js";
import { wait, sleep } from "@injected/utils/async.js";
import { invoke, confirm } from "@injected/utils/backend.js";
import { answerPage, lastFilled } from "@injected/chaoxing/questions/page.js";
import { SELECTORS } from "@injected/chaoxing/selectors.js";
import { reviewBeforeSubmit } from "@injected/chaoxing/questions/review.js";
const page =
  /** @type {Window & typeof globalThis & {saveWork(options: {silentSuccess: boolean, success(): void, failure(data: {msg: string}): void}): void}} */ (
    window
  );

const saveWork = () =>
  new Promise((resolve, reject) => {
    page.saveWork({
      silentSuccess: true,
      success: () => resolve(undefined),
      failure: (data) => reject(new Error(data.msg)),
    });
  });

/**
 * 在页面上查找提交确认弹窗里的「提交」按钮，跳过页面本身的提交按钮（FieldViviee/uxuescript 99a9003）。
 * @returns {HTMLElement|null}
 */
const findConfirmSubmit = () => {
  const nodes = /** @type {HTMLElement[]} */ (
    Array.from(
      document.querySelectorAll(SELECTORS.workExam.submit.confirmCandidates),
    )
  );
  const visible = nodes.filter((el) => {
    if (!/^提交$/.test((el.textContent || "").trim())) return false;
    if (el.classList.contains("completeBtn")) return false;
    return el.offsetParent !== null;
  });
  return (
    visible.find((el) =>
      el.closest("[class*='pop'], [class*='Pop'], .maskDiv, .layui-layer"),
    ) ??
    visible[0] ??
    null
  );
};

/** 是否已进入提交结果页。 */
const submitted = () =>
  window.location.pathname.includes(SELECTORS.workExam.submit.donePath) ||
  SELECTORS.workExam.submit.doneText.test(document.body.innerText);

/**
 * 点击页面提交按钮，并在出现二次确认弹窗时点击确认，等待进入结果页。
 * @returns {Promise<boolean>} 是否确认已提交。
 */
const submitWork = async () => {
  const { submit } = SELECTORS.workExam;
  const button = await wait.element(null, submit.button, document, false);
  if (!button) return false;
  button.click();
  if (
    await wait.until(
      () => window.location.pathname.includes(submit.donePath) || null,
      4000,
    )
  )
    return true;
  const confirmButton = await wait.until(findConfirmSubmit, 10000, 250);
  if (!confirmButton) return submitted();
  confirmButton.click();
  return (await wait.until(() => submitted() || null, 30000, 500)) === true;
};

/**
 * uXueScript iOS 1.2 (33)：作业逐题进度（实时活动「已答 n 题」）。page.js 每真正填好一题才会
 * `lastFilled.push` 一次（跳过、需人工处理、未通过自查的题不会），这里在那之后经日志通道告诉应用
 * `{type: "fillProgress", filled, total}`；任何错误都吞掉，绝不打断填写。返回还原函数。
 * @param {Element} form
 * @returns {() => void}
 */
const reportFillProgress = (form) => {
  try {
    const total = form.querySelectorAll(SELECTORS.workExam.question).length;
    const internals =
      /** @type {Window & {__TAURI_INTERNALS__?: {metadata?: {currentWebview?: {label?: string}}}}} */ (
        window
      ).__TAURI_INTERNALS__;
    const webview = internals?.metadata?.currentWebview?.label ?? "";
    const push = lastFilled.push;
    /** @param {...{id: string, kind: string, content: string}} items */
    lastFilled.push = function (...items) {
      const filled = push.apply(this, items);
      try {
        const message = JSON.stringify({
          type: "fillProgress",
          filled,
          total,
          webview,
        });
        const sent = invoke?.("plugin:log|log", {
          level: 3,
          message: `[uxs:fillProgress] ${message}`,
        });
        if (sent && typeof sent.catch === "function") sent.catch(() => {});
      } catch {
        // 进度只是显示用，出错就不报。
      }
      return filled;
    };
    return () => {
      try {
        delete (/** @type {{push?: unknown}} */ (lastFilled).push);
      } catch {
        // 还原失败不影响作业。
      }
    };
  } catch {
    return () => {};
  }
};

/**
 * 确认启动后提取整份作业、请求后端求解、填写并暂存；默认不自动提交。
 * uXueScript iOS 1.1「作业全部作答后自动提交」（默认关闭）：开启且每道题都有答案时自动提交，
 * 开启「提交前复核」时先请用户确认。
 * @returns {Promise<void>}
 */
export const main = async () => {
  if (!invoke) {
    await confirm("未检测到后端，无法自动答题。");
    return;
  }
  /** @type {string[]} */
  let skipped;
  try {
    const options = await invoke("options");
    config.switchingCd = options.switchingCd ?? null;
    const flags = /** @type {Record<string, unknown>} */ (
      /** @type {unknown} */ (options)
    );
    config.autoSubmitWork = flags.autoSubmitWork === true;
    config.reviewBeforeSubmit = flags.reviewBeforeSubmit === true;
    if (
      !(await confirm(
        config.autoSubmitWork
          ? "是否开始作业答题？每道题都填好后会自动提交（设置里可以关闭）；有题目需要人工处理时只暂存、不提交。\n\n含图片的题目需要当前模型支持视觉输入；否则图片可能被忽略，答案可能不准确。"
          : "是否开始作业答题？答案填写完成后将暂存，不会自动提交。\n\n含图片的题目需要当前模型支持视觉输入；否则图片可能被忽略，答案可能不准确。",
      ))
    )
      return;
    const form = await wait.element(null, SELECTORS.workExam.form, document);
    const restoreProgress = reportFillProgress(form);
    try {
      skipped = await answerPage(form, SELECTORS.workExam, true);
    } finally {
      restoreProgress();
    }
    await saveWork();
    if (config.autoSubmitWork && skipped.length === 0) {
      if (await reviewBeforeSubmit("作业")) {
        await sleep(1500, 20);
        if (await submitWork()) {
          await confirm("答案已填写，作业已自动提交。");
          return;
        }
        await confirm(
          "答案已填写并暂存，但自动提交没有完成，请核对后自行提交。",
        );
        return;
      }
      await confirm("答案已填写并暂存，用户选择暂不提交，请核对后自行提交。");
      return;
    }
  } catch (error) {
    console.error("作业处理失败", error);
    await confirm(
      `作业处理失败：${error instanceof Error ? error.message : String(error)}`,
    );
    return;
  }
  await confirm(
    `答案已填写并暂存，请核对答案后自行提交；如有图片题，请确认当前模型具备视觉能力。\n\n如果发现大量题目未作答或未保存，可尝试在课程设置（Course）中调长等待时间（Delay），再重新填写；提交前请检查并手动保存。${skipped.length ? `\n需人工处理的题号：${skipped.join("、")}` : ""}`,
  );
};
