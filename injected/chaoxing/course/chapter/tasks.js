import { config, cooldown } from "@injected/chaoxing/runtime.js";
import { emit, safeRun } from "@injected/chaoxing/course/runtime.js";
import { handleVideo } from "@injected/chaoxing/course/chapter/tasks/video.js";
import { handleAudio } from "@injected/chaoxing/course/chapter/tasks/audio.js";
import { handlePDF } from "@injected/chaoxing/course/chapter/tasks/pdf.js";
import {
  handleQuiz,
  handleUnmarkedQuiz,
} from "@injected/chaoxing/course/chapter/tasks/quiz.js";
import { handleClassroom } from "@injected/chaoxing/course/chapter/tasks/classroom.js";
import { handleDiscuss } from "@injected/chaoxing/course/chapter/tasks/discuss.js";
import {
  handleOtherQuestions,
  otherTasksEnabled,
} from "@injected/chaoxing/course/chapter/tasks/other.js";
import { wait, assert, sleep } from "@injected/utils/async.js";
import { SELECTORS } from "@injected/chaoxing/selectors.js";
import { hasPendingReview } from "@injected/chaoxing/course/chapter/tasks/pending-review.js";
/**
 * @param {Document} taskDoc
 */
const classifyTask = (taskDoc) => {
  const url = taskDoc.location.href;
  if (url.includes(SELECTORS.urls.video)) return "Video";
  if (url.includes(SELECTORS.urls.audio)) return "Audio";
  if (url.includes(SELECTORS.urls.pdf)) return "PDF";
  if (url.includes(SELECTORS.urls.quiz)) return "Quiz";
  if (url.includes(SELECTORS.urls.classroom)) return "Classroom";
  if (url.includes(SELECTORS.urls.discuss)) return "Discuss";
  return "Other";
};

/** @type {Partial<Record<ReturnType<typeof classifyTask>, (document: Document, container: Element) => Promise<void | boolean>>>} */
const handlers = {
  Video: handleVideo,
  Audio: handleAudio,
  PDF: handlePDF,
  Quiz: handleQuiz,
  Classroom: handleClassroom,
  Discuss: handleDiscuss,
};

/** 讨论任务点回帖后，平台标记完成可能要等刷新；最多等这么久就继续下一个任务点。 */
const DISCUSS_COMPLETE_WAIT_MS = 20000;

/**
 * 等待任务点容器出现平台完成标记；已完成时立即返回。
 * 1.7.3 (79) / Android 1.0 Alpha 4：提交后老师尚未批阅时，平台不会打完成标记；只有明确出现
 * 「待批阅」类提示才按已处理返回 "review"，没有提示时仍继续等待（不改原判定）。
 * @param {Element} container 任务点外层容器。
 * @returns {Promise<"finished" | "review">}
 */
const taskPointComplete = (container) => {
  console.info("开始监控任务点完成情况");
  const isDone = () =>
    container.classList.contains(SELECTORS.taskPoint.finishedClass);
  if (isDone()) return Promise.resolve("finished");
  if (hasPendingReview(container)) return Promise.resolve("review");

  return new Promise((resolve) => {
    const observer = new MutationObserver(() => {
      if (isDone()) {
        observer.disconnect();
        console.info("任务点在 DOM 中已更新为完成状态");
        resolve("finished");
      } else if (hasPendingReview(container)) {
        observer.disconnect();
        console.info("任务点显示待批阅，视为已处理，继续下一个任务点");
        resolve("review");
      }
    });
    observer.observe(container, {
      attributes: true,
      attributeFilter: ["class"],
      childList: true,
      characterData: true,
      subtree: true,
    });
  });
};

/**
 * 按框架 URL 分发当前页签的任务点，普通模式等待平台完成标记。
 * @param {Document} chapterDoc 页签对应的章节框架文档。
 * @returns {Promise<void>}
 */
export const handleTab = async (chapterDoc) => {
  const debugging = config.debugTaskTypes.length > 0;
  const containers = await wait.elements(
    null,
    debugging
      ? SELECTORS.taskPoint.attachmentSelector
      : SELECTORS.taskPoint.containerSelector,
    chapterDoc,
    // 1.2 Beta (29)：开启「无任务点标记的章节测验也作答」时，没有任务点的页签不算失败。
    debugging || config.answerUnmarkedQuiz ? false : "",
  );
  for (const [index, container] of containers.entries()) {
    const taskInfo = `第 ${index + 1}/${containers.length} 个任务点`;
    const hasWatchDuration = container
      .querySelector(SELECTORS.taskPoint.condition)
      ?.textContent?.includes("观看时长");
    if (hasWatchDuration) {
      if (config.keepSpeedOnWatchDuration) {
        // uXueScript iOS 1.1「观看时长任务保留倍速」（默认关闭，FieldViviee/uxuescript 8344755）。
        console.warn(
          config.lockSpeed != null
            ? `${taskInfo} 有观看时长要求，仍保持 ${config.lockSpeed}x 倍速锁定`
            : `${taskInfo} 有观看时长要求，未配置倍速，保持原速`,
        );
      } else {
        config.lockSpeed = null;
        console.warn(`${taskInfo} 有观看时长要求，关闭后续倍速锁定`);
      }
    }
    await wait.element(
      null,
      SELECTORS.taskPoint.iframeTag,
      container,
      "未找到任务点 iframe 节点",
    );
    const taskDoc = await wait.iframeDoc(
      null,
      SELECTORS.taskPoint.iframeTag,
      container,
      "获取任务文档失败，文档对象为空",
    );
    console.info(taskInfo);

    const type = classifyTask(taskDoc);
    if (debugging && !config.debugTaskTypes.includes(type)) continue;
    await emit.taskProgress(index, type);
    const handler = handlers[type];
    if (
      !debugging &&
      container.classList.contains(SELECTORS.taskPoint.finishedClass)
    ) {
      console.info(`${taskInfo} 已完成，自动跳过`);
      continue;
    }

    if (type === "Discuss" && !config.autoDiscuss) {
      console.info(
        `${taskInfo} 是讨论任务点，「讨论任务点自动回帖」未开启，跳过`,
      );
      continue;
    }

    // uXueScript iOS 1.3 Beta (39)「其他任务点里的题也作答（实验）」（默认关闭）：
    // 认得出题目就作答并提交，认不出照旧跳过并记日志。
    if (type === "Other" && !debugging && (await otherTasksEnabled())) {
      await cooldown();
      await safeRun(async () => {
        assert(config.hasBackend, "未开启后端服务，无法处理Other任务点");
        const result = await handleOtherQuestions(taskDoc, container);
        if (result === "none") {
          console.info(
            `${taskInfo} 是其他类型任务点，未识别到题目，跳过：${taskDoc.location.href}`,
          );
          return;
        }
        // 1.3 Beta (41): user chose 「跳过」 at the detection prompt — leave the task point as is.
        if (result === "skipped") {
          console.info(`${taskInfo} 检测到题目，用户选择跳过`);
          return;
        }
        if (result === "quiz") return;
        const done = await Promise.race([
          taskPointComplete(container),
          sleep(DISCUSS_COMPLETE_WAIT_MS).then(() => false),
        ]);
        if (done === "review")
          console.info(`${taskInfo} 显示待批阅，视为已处理，继续下一个任务点`);
        else if (!done)
          console.warn(
            `${taskInfo} 题目已处理，平台暂未标记完成，继续下一个任务点`,
          );
      }, `${taskInfo} 处理异常，自动跳过，任务点类别：${type}`);
      continue;
    }

    await cooldown();
    await safeRun(async () => {
      assert(handler, `未识别的任务点类型: ${taskDoc.location.href}`);
      if (type === "Quiz" || type === "Classroom" || type === "Discuss")
        assert(config.hasBackend, `未开启后端服务，无法处理${type}任务点`);

      const navigated = await handler(taskDoc, container);
      if (debugging) return;
      // 讨论话题页已打开：本页面即将离开，像课堂回看一样等它回来。
      if (type === "Discuss" && navigated !== true) {
        const done = await Promise.race([
          taskPointComplete(container),
          sleep(DISCUSS_COMPLETE_WAIT_MS).then(() => false),
        ]);
        if (done === "review")
          console.info(`${taskInfo} 讨论显示待批阅，视为已处理，继续下一个任务点`);
        else if (!done)
          console.warn(
            `${taskInfo} 讨论已处理，平台暂未标记完成，继续下一个任务点`,
          );
        return;
      }
      const outcome = await taskPointComplete(container);
      if (outcome === "review")
        console.info(`${taskInfo} 显示待批阅，视为已处理，继续下一个任务点`);
    }, `${taskInfo} 处理异常，自动跳过，任务点类别：${type}`);
  }
  if (config.answerUnmarkedQuiz && !debugging)
    await handleUnmarkedQuizzes(chapterDoc);
};

/**
 * uXueScript iOS 1.2 Beta (29)「无任务点标记的章节测验也作答」（默认关闭，上游 issue #72）：
 * 任务点都处理完后，再找本页签里没有任务点标记的测验附件，逐个作答并提交一次。
 * 其他没有任务点标记的附件（视频、文档等）不处理。
 * @param {Document} chapterDoc 页签对应的章节框架文档。
 * @returns {Promise<void>}
 */
const handleUnmarkedQuizzes = async (chapterDoc) => {
  const unmarked = [
    ...chapterDoc.querySelectorAll(SELECTORS.taskPoint.attachmentSelector),
  ].filter(
    (attachment) => !attachment.matches(SELECTORS.taskPoint.containerSelector),
  );
  if (!unmarked.length) return;
  let handled = 0;
  for (const [index, attachment] of unmarked.entries()) {
    const info = `第 ${index + 1}/${unmarked.length} 个无任务点标记的附件`;
    const taskDoc = await wait
      .iframeDoc(
        null,
        SELECTORS.taskPoint.iframeTag,
        attachment,
        "获取附件文档失败，文档对象为空",
      )
      .catch(() => null);
    if (!taskDoc || classifyTask(taskDoc) !== "Quiz") continue;
    handled += 1;
    await cooldown();
    await safeRun(async () => {
      assert(config.hasBackend, "未开启后端服务，无法处理Quiz任务点");
      await handleUnmarkedQuiz(taskDoc);
    }, `${info}（测验）处理异常，自动跳过`);
  }
  if (handled) console.info(`本页签处理了 ${handled} 个无任务点标记的测验`);
};
