// uXueScript iOS 1.3 Beta (41): page-side reader for the app switches that must reach a course / exam page
// without changing the web layer (Web/, the `options` bridge reply). The page logs `[uxs:flags?]`, the app
// writes `window.__uxsFlags` into the page; no reply within 3 s falls back to safe defaults
// (other tasks off, exam auto-submit off, detection prompt on).
import { wait } from "@injected/utils/async.js";
import { invoke } from "@injected/utils/backend.js";

/**
 * @typedef {{
 *   answerOtherTasks?: boolean,
 *   autoSubmitExam?: boolean,
 *   promptOnDetectedQuestions?: boolean
 * }} PageFlagValues
 */

/** @returns {Promise<PageFlagValues>} */
export const readPageFlags = async () => {
  const page = /** @type {Window & {__uxsFlags?: PageFlagValues}} */ (window);
  page.__uxsFlags = undefined;
  try {
    const sent = invoke?.("plugin:log|log", {
      level: 3,
      message: "[uxs:flags?] 读取页面开关",
    });
    if (sent && typeof sent.catch === "function") sent.catch(() => {});
  } catch {
    return {};
  }
  const flags = await wait.until(() => page.__uxsFlags ?? null, 3000, 100);
  return flags && typeof flags === "object" ? flags : {};
};

/**
 * Resolved switches with defaults: other tasks off, exam auto-submit off (ask first), detection prompt on.
 * @returns {Promise<required<PageFlagValues>>}
 */
export const readPageSwitches = async () => {
  const flags = await readPageFlags();
  return {
    answerOtherTasks: flags.answerOtherTasks === true,
    autoSubmitExam: flags.autoSubmitExam === true,
    promptOnDetectedQuestions: flags.promptOnDetectedQuestions !== false,
  };
};
