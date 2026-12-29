// uXueScript 1.7.3 (79) / Android 1.0 Alpha 4：任务点提交后等待老师批阅时，平台不会打上完成标记。
// 1.7.4 (80)：覆盖批阅 / 批改 / 评阅及「进行中」写法；只匹配等待态，排除「已批阅 / 批阅完成」。
const PENDING_REVIEW =
  /(?:等待|待)(?:教师|老师)?(?:批阅|批改|评阅)|(?:教师|老师)?(?:批阅|批改|评阅)中/;

/** @param {unknown} root */
const textOf = (root) => {
  try {
    const body =
      /** @type {{body?: {innerText?: string}, textContent?: string, innerText?: string} | null} */ (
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
