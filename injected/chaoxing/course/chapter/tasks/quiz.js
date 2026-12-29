import { config } from "@injected/chaoxing/runtime.js";
import { wait, assert } from "@injected/utils/async.js";
import { confirm } from "@injected/utils/backend.js";
import {
  answerPage,
  finishAutoFill,
} from "@injected/chaoxing/questions/page.js";
import {
  createRetryState,
  fillRetry,
  recordSubmission,
} from "@injected/chaoxing/course/chapter/tasks/quiz/retry.js";
import { SELECTORS } from "@injected/chaoxing/selectors.js";
import { hasPendingReview } from "@injected/chaoxing/course/chapter/tasks/pending-review.js";
import { reviewBeforeSubmit } from "@injected/chaoxing/questions/review.js";

/** @param {Document} quizDoc */
const quizStage = (quizDoc) => {
  const failed = quizDoc
    .querySelector(SELECTORS.quiz.status)
    ?.textContent.includes("未达到及格线");
  if (!failed) return "model";
  return quizDoc.querySelector(
    `${SELECTORS.quiz.answerBox} ${SELECTORS.quiz.answerContent}`,
  )
    ? "feedback"
    : "trial";
};

/**
 * 在当前窗口及嵌套 iframe 中查找提交确认弹窗（FieldViviee/uxuescript 8344755）。
 * @returns {{ modal: HTMLElement, ok: HTMLElement } | null}
 */
const findConfirmModal = () => {
  /**
   * @param {Window | null} win
   * @param {number} depth
   * @returns {{ modal: HTMLElement, ok: HTMLElement } | null}
   */
  const scan = (win, depth) => {
    if (!win || depth > 4) return null;
    try {
      const doc = win.document;
      if (!doc) return null;
      const modal = /** @type {HTMLElement|null} */ (
        doc.querySelector(SELECTORS.quiz.modalId)
      );
      if (modal) {
        const ok = /** @type {HTMLElement|null} */ (
          modal.querySelector(SELECTORS.quiz.modalOkBtnId) ||
            doc.querySelector(SELECTORS.quiz.modalOkBtnId)
        );
        if (ok) return { modal, ok };
      }
      for (const frame of doc.querySelectorAll("iframe")) {
        const found = scan(frame.contentWindow, depth + 1);
        if (found) return found;
      }
    } catch {
      // 跨域框架无法读取，跳过。
    }
    return null;
  };
  return scan(window, 0);
};

/** @param {HTMLElement} modal */
const isShown = (modal) =>
  (modal.ownerDocument.defaultView ?? window).getComputedStyle(modal)
    .display !== "none";

/** @param {HTMLElement} modal */
const isFailurePrompt = (modal) =>
  modal
    .querySelector(SELECTORS.quiz.modalContentId)
    ?.textContent.includes("未达到及格线") === true;

/**
 * 补点迟到的提交确认弹窗；未及格提示交给 dismissFailurePrompt 处理。
 * @returns {boolean}
 */
const dismissConfirmIfShown = () => {
  const found = findConfirmModal();
  if (!found || !isShown(found.modal) || isFailurePrompt(found.modal))
    return false;
  found.ok.click();
  console.info("补点提交确认弹窗");
  return true;
};

const confirmSubmission = async () => {
  // 弹窗可能出现在嵌套 iframe 中，最多等 90 秒；没等到通常是已直接提交，继续等结果。
  const shown = await wait.until(() => {
    const found = findConfirmModal();
    return found && isShown(found.modal) ? found : null;
  }, 90000);
  if (!shown) {
    console.warn("未等到提交确认弹窗，可能已直接提交成功，继续等待测验结果");
    return;
  }
  shown.ok.click();
  const closed = await wait.until(() => {
    const found = findConfirmModal();
    if (!found || !isShown(found.modal)) return true;
    return isFailurePrompt(found.modal) ? true : null;
  });
  assert(closed, "等待提交确认弹窗关闭超时");
};

/** @param {Document} quizDoc @param {import("@injected/chaoxing/course/chapter/tasks/quiz/retry.js").RetryState} state */
const submitQuiz = async (quizDoc, state) => {
  if (config.debugTaskTypes.includes("Quiz")) {
    assert(
      await confirm(
        "[DEBUG] 答案已自动填充完成。点击[确定]继续提交，点击[取消]中断提交。",
      ),
      "调试中断：用户取消了 Quiz 提交",
    );
  }
  const submitBtn = await wait.element(
    null,
    SELECTORS.quiz.btnSubmitClass,
    quizDoc,
    "未找到题目提交按钮",
  );
  // uXueScript iOS 1.1「提交前复核」（默认关闭）：用户确认后才提交。
  assert(
    await reviewBeforeSubmit("章节测验"),
    "用户在提交前复核中选择暂不提交，本测验留给用户处理",
  );
  recordSubmission(quizDoc, state);
  submitBtn.click();

  await confirmSubmission();
  console.info("已确认提交测验答案");
};

const dismissFailurePrompt = () => {
  const modal = document.querySelector(SELECTORS.quiz.modalId);
  const content = document.querySelector(SELECTORS.quiz.modalContentId);
  if (
    !modal ||
    getComputedStyle(modal).display === "none" ||
    !content?.textContent.includes("未达到及格线")
  )
    return false;
  const button = /** @type {HTMLElement|null} */ (
    modal.querySelector(SELECTORS.quiz.modalOkBtnId)
  );
  assert(button, "未找到未及格提示确认按钮");
  button.click();
  return true;
};

/**
 * @param {Document} taskDoc
 * @param {Document} oldDoc
 * @param {Element} container
 * @returns {Promise<Document>}
 */
const waitForResult = async (taskDoc, oldDoc, container) => {
  let dismissedFailure = false;
  const next = await wait.until(() => {
    if (container.classList.contains(SELECTORS.taskPoint.finishedClass))
      return oldDoc;
    // 1.7.3 (79) / Android 1.0 Alpha 4：提交后明确显示待批阅，不再等待完成标记。
    if (hasPendingReview(container, taskDoc)) {
      console.info("测验已提交，任务点显示待批阅，视为已处理");
      return oldDoc;
    }
    if (!dismissedFailure && dismissFailurePrompt()) dismissedFailure = true;
    dismissConfirmIfShown();
    const frame = /** @type {HTMLIFrameElement|null} */ (
      taskDoc.querySelector(SELECTORS.quiz.frameContentId)
    );
    const doc = frame?.contentDocument;
    if (doc && doc !== oldDoc && doc.body?.children.length) {
      if (hasPendingReview(doc)) {
        console.info("测验结果页显示待批阅，视为已处理");
        return oldDoc;
      }
      if (
        doc
          .querySelector(SELECTORS.quiz.status)
          ?.textContent.includes("未达到及格线")
      )
        return doc;
    }
    return null;
  }, 60000);
  assert(next, "等待测验结果或任务点完成超时");
  return next;
};

/**
 * 提取章节测验题目与字体交给后端求解，填写后自动提交。
 * @param {Document} taskDoc 包含答题框架的测验任务点文档。
 * @param {Element} container 任务点外层容器。
 * @returns {Promise<void>}
 */
export const handleQuiz = async (taskDoc, container) => {
  console.info("开始处理Quiz任务点");
  let quizDoc = await wait.iframeDoc(
    null,
    SELECTORS.quiz.frameContentId,
    taskDoc,
    "获取答题框架文档超时",
  );
  const state = createRetryState();
  const debugging = config.debugTaskTypes.includes("Quiz");
  while (
    debugging ||
    (!container.classList.contains(SELECTORS.taskPoint.finishedClass) &&
      !hasPendingReview(container, taskDoc))
  ) {
    const stage = quizStage(quizDoc);
    if (stage === "model") {
      const skipped = await answerPage(quizDoc, SELECTORS.quiz, false, false);
      assert(
        skipped.length === 0,
        `存在未作答的题目（未支持题型、答案未通过自查或图片无法读取），停止提交：${skipped.join("、")}`,
      );
    } else {
      console.info(
        stage === "feedback"
          ? "按判分反馈修补答案"
          : "无判分反馈，尝试其他答案",
      );
      if (!state.combinations.size) recordSubmission(quizDoc, state);
      await fillRetry(quizDoc, state, stage === "feedback");
    }
    await submitQuiz(quizDoc, state);
    if (debugging) {
      finishAutoFill();
      return;
    }
    quizDoc = await waitForResult(taskDoc, quizDoc, container);
  }
  finishAutoFill();
  console.info("测验任务点已完成");
};

/**
 * uXueScript iOS 1.2 Beta (29)「无任务点标记的章节测验也作答」（默认关闭，上游 issue #72）：
 * 没有任务点标记的测验没有平台完成标记可等，所以只作答并提交一次——已提交过（没有提交按钮）
 * 就跳过；有题未作答就不提交；不做未及格重试。提交前复核照常生效。
 * @param {Document} taskDoc 测验附件文档。
 * @returns {Promise<void>}
 */
export const handleUnmarkedQuiz = async (taskDoc) => {
  console.info("开始处理无任务点标记的测验");
  const quizDoc = await wait.iframeDoc(
    null,
    SELECTORS.quiz.frameContentId,
    taskDoc,
    "获取答题框架文档超时",
  );
  const ready = await wait.until(
    () =>
      quizDoc.querySelector(SELECTORS.quiz.btnSubmitClass) ? "open" : null,
    10000,
  );
  if (ready !== "open") {
    console.info("该测验没有提交按钮（可能已提交过），跳过");
    return;
  }
  const skipped = await answerPage(quizDoc, SELECTORS.quiz, false, false);
  assert(
    skipped.length === 0,
    `存在未作答的题目（未支持题型、答案未通过自查或图片无法读取），停止提交：${skipped.join("、")}`,
  );
  await submitQuiz(quizDoc, createRetryState());
  finishAutoFill();
  console.info("无任务点标记的测验已提交");
};
