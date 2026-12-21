import { main as redirect } from "./course-redirect.js";
import { main as init } from "./iframe-init.js";
import { main as mute } from "./classroom-mute.js";
import { main as metadata } from "./course-list-metadata.js";
import { main as discuss } from "./course/chapter/tasks/discuss.js";

/** 保留原先分开注入时的执行顺序和异常隔离。 */
export function main() {
  for (const [name, install] of Object.entries({
    redirect,
    init,
    mute,
    metadata,
    // uXueScript iOS 1.1：讨论话题页（仅本软件带标记打开的顶层页面）自动回帖。
    discuss,
  })) {
    try {
      install();
    } catch (error) {
      console.error(`[frame] ${name} 初始化失败`, error);
    }
  }
}
