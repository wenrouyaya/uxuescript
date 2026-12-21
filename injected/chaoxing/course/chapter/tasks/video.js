import { config } from "@injected/chaoxing/runtime.js";
import { confirm } from "@injected/utils/backend.js";
import { SELECTORS } from "@injected/chaoxing/selectors.js";
import { handleInteractiveQuiz } from "./interactive.js";
import { handleVideoAnnotations } from "./annotation.js";
import { getVideoTimelineData } from "./timeline.js";
import { muteVideo, applySpeed } from "./media.js";
import { wait, sleep, assert } from "@injected/utils/async.js";

/** 距结尾不足这么多秒才算「最后一秒」。 */
const STUCK_TAIL_S = 1;
/** 在最后一秒停住这么久（播放位置不再前进）才恢复。 */
const STUCK_WAIT_MS = 10000;
const STUCK_POLL_MS = 1000;

/**
 * uXueScript iOS 1.2 Beta (29)：视频停在最后一秒不结束时的保守恢复（上游 issue #4）。
 * 只在距结尾不足 1 秒、尚未 ended、播放位置 10 秒没有前进、且时间轴上没有互动题/批注时，
 * 跳到结尾并继续播放一次，让播放器走正常的结束流程；之后不再尝试（不循环）。
 * 任务点已完成、视频已结束或元素已移除时自动停止。离结尾超过 1 秒的视频永远不会被跳过。
 * @param {HTMLMediaElement} videoEl 视频控件。
 * @param {() => boolean} isDone 任务点是否已完成。
 * @param {() => boolean} [isBlocked] 时间轴上是否有待处理的互动题或批注。
 * @returns {() => void} 停止监视。
 */
export const watchStuckEnd = (videoEl, isDone, isBlocked = () => false) => {
  let last = -1;
  let since = Date.now();
  const timer = setInterval(() => {
    if (!videoEl.isConnected || videoEl.ended || isDone()) {
      clearInterval(timer);
      return;
    }
    const duration = videoEl.duration;
    const time = videoEl.currentTime;
    const nearEnd =
      Number.isFinite(duration) &&
      duration > 0 &&
      duration - time <= STUCK_TAIL_S;
    if (!nearEnd || time !== last || isBlocked()) {
      last = time;
      since = Date.now();
      return;
    }
    if (Date.now() - since < STUCK_WAIT_MS) return;
    clearInterval(timer);
    console.warn(
      `视频停在最后一秒（${time.toFixed(1)}/${duration.toFixed(1)} 秒）超过 ${STUCK_WAIT_MS / 1000} 秒未结束，跳到结尾一次`,
    );
    try {
      videoEl.currentTime = duration;
      const playing = videoEl.play?.();
      if (playing && typeof playing.catch === "function")
        playing.catch(() => {});
    } catch (error) {
      console.warn("视频结尾恢复失败", error);
    }
  }, STUCK_POLL_MS);
  return () => clearInterval(timer);
};

/**
 * 启动视频，应用音量和倍速配置，独立处理视频互动题与批注。
 * @param {Document} taskDoc 视频任务点文档。
 * @param {Element} [container] 任务点外层容器。
 * @returns {Promise<void>}
 */
export const handleVideo = async (taskDoc, container) => {
  console.info("开始处理Video任务点");
  const launchBtn = await wait.element(
    null,
    SELECTORS.video.launchBtnClass,
    taskDoc,
    "未找到视频播放按钮",
  );
  const videoEl = /** @type {HTMLVideoElement} */ (
    await wait.element(null, SELECTORS.video.tag, taskDoc, "未找到视频播放控件")
  );
  if (config.muteVideo) muteVideo(videoEl);

  const isStarted = await wait.until(() => {
    if (videoEl.currentTime > 0 && !videoEl.paused) return true;
    launchBtn.click();
    return null;
  });
  if (!isStarted) throw new Error("视频多次尝试无法启动播放");

  // uXueScript iOS 1.1「观看时长任务保留倍速」（默认关闭，FieldViviee/uxuescript 8344755）：
  // 开启后只有明确标注「不可倍速」的任务点按原速播放。
  const conditionText =
    container
      ?.querySelector?.(SELECTORS.taskPoint.condition)
      ?.textContent?.trim() || "";
  const strictTiming =
    config.keepSpeedOnWatchDuration && conditionText.includes("不可倍速");
  if (config.lockSpeed != null && !strictTiming)
    applySpeed(videoEl, config.lockSpeed);
  else if (strictTiming)
    console.warn(
      `该任务点禁止倍速，按 1.0x 原速播放（配置倍速 ${config.lockSpeed ?? "未设置"} 不生效）`,
    );
  const { timeline, quizDatas, annotationDatas, validationUrl2 } =
    await getVideoTimelineData(taskDoc);
  if (container && !config.debugTaskTypes.includes("Video"))
    watchStuckEnd(
      videoEl,
      () => container.classList.contains(SELECTORS.taskPoint.finishedClass),
      () =>
        !!(
          timeline?.querySelector?.(SELECTORS.video.quizClass) ||
          timeline?.querySelector?.(SELECTORS.video.annotationContinueClass)
        ),
    );
  await Promise.all([
    handleInteractiveQuiz(timeline, videoEl, quizDatas, validationUrl2),
    handleVideoAnnotations(timeline, videoEl, annotationDatas),
  ]);
  console.info("Video任务点处理完成");

  if (config.debugTaskTypes.includes("Video")) {
    await sleep(5000);
    assert(
      await confirm(
        "[DEBUG] Video 任务点处理完成。点击 [确定] 继续，点击 [取消] 中断。",
      ),
      "调试中断：用户取消了 Video 任务点",
    );
  }
};
