// uXueScript iOS 1.3 Beta (41)「考试自动交卷」：
// 整卷预览与逐题模式共用。开着开关时答完直接交卷；关闭时先弹「是否提交？」：
// 选是帮用户交卷，选否停在页面、已填答案保留。交卷优先调用考试页自己的 submitForm(false, true, cb)，
// 找不到时回退为点击页面上的交卷按钮并确认弹窗；不截图、不发起网络请求、不改页面配置。
import { wait } from "@injected/utils/async.js";
import { confirm } from "@injected/utils/backend.js";
import { SELECTORS } from "@injected/chaoxing/selectors.js";

const sameOriginDocs = (doc, depth = 0, out = []) => {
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

/** 可见、未禁用。 */
const isUsable = (el) => {
  const doc = el.ownerDocument;
  const view = doc?.defaultView ?? window;
  const style = view.getComputedStyle(el);
  if (style.display === "none" || style.visibility === "hidden") return false;
  if (/** @type {HTMLButtonElement} */ (el).disabled) return false;
  return !el.hasAttribute("hidden");
};

/** @param {Document} doc */
export const findExamSubmitButton = (doc) => {
  const known = /** @type {HTMLElement | null} */ (
    doc.querySelector(
      [
        "#submitBtn",
        "#submitButton",
        "#btnSubmit",
        "[id*='submit' i]",
        "[class*='submit' i]",
        "a.completeBtn",
        "a.btnSubmit",
      ].join(", ")
    )
  );
  const labeled = /^(交卷|提交试卷|提交|确定提交)$/;
  const candidates = /** @type {HTMLElement[]} */ (
    Array.from(
      doc.querySelectorAll(
        "a, button, input[type='button'], input[type='submit']",
      ),
    )
  ).filter((el) => {
    const text =
      el.tagName === "INPUT"
        ? /** @type {HTMLInputElement} */ (el).value.trim()
        : (el.textContent || "").trim();
    return labeled.test(text) && isUsable(el);
  });
  if (known && isUsable(known)) {
    const text =
      known.tagName === "INPUT"
        ? /** @type {HTMLInputElement} */ (known).value.trim()
        : (known.textContent || "").trim();
    if (!text || labeled.test(text)) return known;
  }
  return candidates[0] ?? null;
};

/** 在页面及同源框架里找交卷确认弹窗的确定按钮。 */
const clickExamConfirm = (submitButton) => {
  /** @type {Document[]} */
  let docs = [];
  try {
    docs = sameOriginDocs(window.top?.document ?? document);
  } catch {
    docs = sameOriginDocs(document);
  }
  if (!docs.includes(document)) docs.push(document);
  for (const doc of docs) {
    const modal = /** @type {HTMLElement | null} */ (
      doc.querySelector(SELECTORS.quiz.modalId)
    );
    if (modal && isUsable(modal)) {
      const ok = /** @type {HTMLElement | null} */ (
        modal.querySelector(SELECTORS.quiz.modalOkBtnId)
      );
      if (ok && isUsable(ok)) {
        ok.click();
        return true;
      }
    }
    for (const selector of [
      SELECTORS.quiz.modalOkBtnId,
      ".layui-layer-btn0",
      "[role='dialog'] .btn-primary",
      "[class*='pop'] .btn-primary",
    ]) {
      const ok = /** @type {HTMLElement | null} */ (
        doc.querySelector(selector)
      );
      if (ok && ok !== submitButton && isUsable(ok)) {
        ok.click();
        return true;
      }
    }
    const nodes = /** @type {HTMLElement[]} */ (
      Array.from(
        doc.querySelectorAll(
          [
            "[role='dialog'] a",
            "[role='dialog'] button",
            "[class*='pop'] a",
            "[class*='Pop'] a",
            "[class*='pop'] button",
            "[class*='Pop'] button",
            "[class*='dialog'] a",
            "[class*='dialog'] button",
            "[class*='modal'] a",
            "[class*='modal'] button",
            ".layui-layer a",
            ".layui-layer button",
            ".maskDiv a",
            ".maskDiv button",
          ].join(", "),
        ),
      )
    );
    const confirmButton = nodes.find((el) => {
      if (el === submitButton) return false;
      if (!isUsable(el)) return false;
      const text = (el.textContent || "").trim();
      return /^(确定|确认|确认交卷|确定交卷|继续交卷|提交|提交试卷)$/.test(text);
    });
    if (confirmButton) {
      confirmButton.click();
      return true;
    }
  }
  return false;
};

const submitted = (beforeHref) => {
  if (window.location.href !== beforeHref) return true;
  const text = document.body?.innerText ?? "";
  return /提交成功|交卷成功|考试已提交|已交卷|查看成绩/.test(text);
};

/**
 * 交卷：先试页面原有的 submitForm(false, true, callback)，失败时点交卷按钮并处理确认弹窗。
 * @returns {Promise<boolean>} 是否确认完成交卷动作。
 */
export const submitExamPaper = async () => {
  const beforeHref = window.location.href;
  const page = /** @type {Window & {submitForm?: Function}} */ (window);
  const topPage = /** @type {Window & {submitForm?: Function}} */ (
    (() => {
      try {
        return window.top ?? window;
      } catch {
        return window;
      }
    })()
  );
  const host =
    typeof page.submitForm === "function"
      ? page
      : typeof topPage.submitForm === "function"
        ? topPage
        : null;
  if (host) {
    let done = false;
    let failed = false;
    try {
      host.submitForm(false, true, () => {
        done = true;
      });
    } catch (error) {
      console.warn("页面 submitForm 交卷调用失败，改用按钮点击", error);
      failed = true;
    }
    if (!failed) {
      const outcome = await wait.until(() => {
        if (done || submitted(beforeHref)) return "done";
        if (clickExamConfirm(null)) return "done";
        return null;
      }, 15000, 250);
      if (outcome) return true;
      // 没有回调、没有弹窗、页面也没变化：再试一次按钮回退，仍没有就报失败。
    }
  }
  const button = findExamSubmitButton(document);
  if (!button) return false;
  button.click();
  const outcome = await wait.until(() => {
    if (submitted(beforeHref)) return "done";
    if (clickExamConfirm(button)) return "done";
    return null;
  }, 12000, 250);
  return outcome === "done";
};

/** 关闭「考试自动交卷」时询问是否提交（原生确认卡片带弹入动画）。 */
export const confirmExamSubmit = (skipped = []) =>
  confirm(
    `答案已填写，是否提交？${skipped.length ? `\n\n需人工处理的题号：${skipped.join("、")}` : ""}\n\n选「是」由本软件提交；选「否」就停在页面，已填的答案保留，请核对后自己交卷。`,
    {
      title: "是否提交",
      confirmLabel: "是，提交",
      cancelLabel: "否，我自己提交",
      readSeconds: 0,
    },
  );

/**
 * 考试填写完成后的统一收尾（整卷预览、逐题模式共用）。
 * @param {{ skipped: string[], autoSubmitExam: boolean }} options
 */
export const finishExamPaper = async ({ skipped, autoSubmitExam }) => {
  const skippedNote = skipped.length
    ? `\n\n需人工处理的题号：${skipped.join("、")}`
    : "";
  if (autoSubmitExam) {
    if (skipped.length) {
      await confirm(
        `答案已填写，但仍有题目需要人工处理，未自动交卷。请核对后自行交卷。${skippedNote}`,
        { title: "考试答题已完成", confirmLabel: "知道了", cancelLabel: "关闭" },
      );
      return;
    }
    const ok = await submitExamPaper();
    if (ok) {
      await confirm("答案已填写并已自动交卷，请留意页面结果。", {
        title: "考试已交卷",
        confirmLabel: "知道了",
        cancelLabel: "关闭",
      });
    } else {
      await confirm(
        "答案已填写，但自动交卷未成功；已填写的答案仍保留在页面上，请检查页面后自行交卷。",
        { title: "交卷未完成", confirmLabel: "知道了", cancelLabel: "关闭" },
      );
    }
    return;
  }
  const yes = await confirmExamSubmit(skipped);
  if (!yes) {
    await confirm("答案已填写并保留在页面上，请核对后自行交卷。", {
      title: "已保留答案",
      confirmLabel: "知道了",
      cancelLabel: "关闭",
    });
    return;
  }
  const ok = await submitExamPaper();
  if (ok) {
    await confirm("答案已填写并已提交，请留意页面结果。", {
      title: "考试已交卷",
      confirmLabel: "知道了",
      cancelLabel: "关闭",
    });
  } else {
    await confirm(
      "答案已填写，但自动交卷未成功；已填写的答案仍保留在页面上，请检查页面后自行交卷。",
      { title: "交卷未完成", confirmLabel: "知道了", cancelLabel: "关闭" },
    );
  }
};
