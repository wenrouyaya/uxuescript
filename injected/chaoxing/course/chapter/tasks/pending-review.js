// uXueScript 1.7.3 (79) / Android 1.0 Alpha 4：任务点提交后等待老师批阅时，平台不会打上完成标记。
// 只有页面或任务点里明确出现「待批阅」类提示，才把本任务点视为已处理并继续；没有提示时保持原逻辑等待。
const PENDING_REVIEW =
  /待批阅|待教师批阅|待老师批阅|等待批阅|等待教师批阅|等待老师批阅/;

/** @param {unknown} root */
const textOf = (root) => {
  try {
    const body = /** @type {{body?: {innerText?: string}, textContent?: string, innerText?: string} | null} */ (
      root
    );
    return String(
      body?.body?.innerText ?? body?.innerText ?? body?.textContent ?? "",
    ).slice(0, 6000);
  } catch {
    return "";
  }
};

/**
 * 任务点容器或任务文档里是否明确显示「待批阅」。
 * @param {...unknown} roots
 * @returns {boolean}
 */
export const hasPendingReview = (...roots) => {
  for (const root of roots) {
    if (root && PENDING_REVIEW.test(textOf(root))) return true;
  }
  return false;
};
