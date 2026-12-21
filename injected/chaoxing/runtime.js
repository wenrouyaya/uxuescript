import { sleep } from "@injected/utils/async.js";
import { invoke } from "@injected/utils/backend.js";

class AppConfig {
  hasBackend = false;
  muteVideo = true;

  /** @type {number | null} */
  lockSpeed = null;

  /** @type {number | null} */
  switchingCd = 1;

  // uXueScript iOS 1.1：以下开关默认关闭，由应用设置经 options 下发。
  /** 讨论任务点自动回帖。 */
  autoDiscuss = false;
  /** 仅要求观看时长的视频任务点保留倍速（「不可倍速」任务点始终原速）。 */
  keepSpeedOnWatchDuration = false;
  /** 作业全部作答后自动提交。 */
  autoSubmitWork = false;
  /** 自动提交前先请用户复核。 */
  reviewBeforeSubmit = false;
  /** uXueScript iOS 1.2 Beta (29)：无任务点标记的章节测验也作答。 */
  answerUnmarkedQuiz = false;

  /**
   * 非空时只处理列出的附件类型，不受任务点标识或完成状态限制，也不等待任务点完成标记；处理后确认，异常时弹窗。
   * @type {Array<"Video" | "Audio" | "PDF" | "Quiz" | "Classroom" | "Other">}
   */
  debugTaskTypes = [];

  async loadFromBackend() {
    if (!invoke) {
      console.info("检测为无后端模式，使用默认配置");
      return;
    }
    try {
      console.info("正在从后端加载配置...");
      const res = await invoke("options");
      this.hasBackend = true;
      this.muteVideo = res.muteWebview ?? this.muteVideo;
      this.lockSpeed = res.lockSpeed ?? null;
      this.switchingCd = res.switchingCd ?? null;
      const flags = /** @type {Record<string, unknown>} */ (
        /** @type {unknown} */ (res)
      );
      this.autoDiscuss = flags.autoDiscuss === true;
      this.keepSpeedOnWatchDuration = flags.keepSpeedOnWatchDuration === true;
      this.autoSubmitWork = flags.autoSubmitWork === true;
      this.reviewBeforeSubmit = flags.reviewBeforeSubmit === true;
      this.answerUnmarkedQuiz = flags.answerUnmarkedQuiz === true;
      console.info("配置设置成功：", this);
    } catch (e) {
      console.error("从后端加载配置失败：", e);
    }
  }
}

/** 当前脚本上下文共享的运行配置。 */
export const config = new AppConfig();

/** 当前课程流程已经确认的课业背景。独立作业、考试有各自的脚本上下文。 */
export const studyContext =
  /** @type {import("../../src/services/cmds").FolioContext} */ ({});

/**
 * 按共享配置等待操作间隔；null 表示关闭，等待时间上下浮动 25%。
 * @returns {Promise<void>}
 */
export const cooldown = async () => {
  if (config.switchingCd != null) await sleep(config.switchingCd * 1000, 25);
};
