import { config } from "@injected/chaoxing/runtime.js";
import { invoke } from "@injected/utils/backend.js";
import { wait, sleep, assert } from "@injected/utils/async.js";
import { SELECTORS } from "@injected/chaoxing/selectors.js";

/**
 * uXueScript iOS 1.1：讨论任务点自动回帖（上游 issue #49），默认关闭。
 *
 * 章节里的讨论任务点只是一张卡片（insertbbs → #frame_content → #topicMainDiv[data]），
 * 话题本身在另一个页面（通常是 groupweb.chaoxing.com 的回复列表），跨域无法在章节页里直接操作。
 * 所以沿用课堂回看的做法：
 * 1. 章节页（handleDiscuss）读到话题地址，加上标记 #uxs-discuss 后用 navigate_to_task 打开；
 * 2. 话题页（runDiscussPage，随 frame 脚本注入，只在带标记的顶层页面运行）：
 *    - 已经回复过（页面上有本账号可删除的回复，或本机记录过）→ 不重复回复；
 *    - 话题下已有回复 → 原样复制最近一条别人的回复；
 *    - 还没有回复 → 让「AI 设置」里选的模型按话题写一条简短的回答；
 *    填好后点发表，确认出现后 return_from_task 回到章节继续。
 * 3. 回到章节后 take_completed_task 认出这个话题已处理，不会再打开一次。
 */

/** 话题地址上的标记：只有本软件打开的话题页才会自动回帖。 */
export const DISCUSS_MARKER = "uxs-discuss";

/** 本机记录“已回过”的 localStorage 键前缀（按话题页面路径）。 */
export const REPLIED_KEY = "uxs-discuss-replied:";

/** AI 回帖的最大长度（字）。 */
export const AI_REPLY_MAX = 120;

const S = SELECTORS.discuss;

/**
 * 讨论卡片所在文档：insertbbs 模块里嵌着 #frame_content。
 * @param {Document} taskDoc
 * @returns {Promise<Document>}
 */
const cardDocument = async (taskDoc) => {
  if (taskDoc.querySelector(S.topicEntry)) return taskDoc;
  return wait.iframeDoc(
    null,
    S.cardFrame,
    taskDoc,
    "获取讨论卡片失败，文档对象为空",
  );
};

/**
 * 只接受学习通自己的讨论地址：groupweb 话题页，或与卡片同域的 bbscircle 页面。
 * @param {URL} target
 * @param {string} cardUrl
 */
export const isDiscussionUrl = (target, cardUrl) => {
  if (target.protocol !== "https:" && target.protocol !== "http:") return false;
  if (target.hostname === "groupweb.chaoxing.com") return true;
  let card;
  try {
    card = new URL(cardUrl);
  } catch {
    return false;
  }
  return (
    target.origin === card.origin && target.pathname.startsWith("/mooc-ans/bbscircle/")
  );
};

/**
 * 章节里的讨论任务点：打开话题页回帖（见文件头说明）。
 * @param {Document} taskDoc 讨论任务点文档。
 * @returns {Promise<boolean>} 是否已打开话题页（本页面即将离开）。
 */
export const handleDiscuss = async (taskDoc) => {
  console.info("开始处理讨论任务点");
  const card = await cardDocument(taskDoc);
  const finished = /** @type {HTMLInputElement|null} */ (
    card.querySelector(S.finishedInput)
  );
  if (finished?.value === "true") {
    console.info("讨论任务点已完成，跳过");
    return false;
  }
  const entry = await wait.element(
    null,
    S.topicEntry,
    card,
    "未找到讨论话题入口",
  );
  const data = entry.getAttribute("data");
  assert(data, "讨论话题入口没有地址");
  const target = new URL(data, card.URL);
  assert(
    isDiscussionUrl(target, card.URL),
    `讨论地址不是学习通的话题页，已跳过：${target.origin}${target.pathname}`,
  );
  target.hash = DISCUSS_MARKER;
  const url = target.href;
  if (await invoke("take_completed_task", { url })) {
    console.info("讨论话题已处理过，继续下一个任务点");
    return false;
  }
  console.info("打开讨论话题页自动回帖");
  await invoke("navigate_to_task", { url });
  return true;
};

// ---------------------------------------------------------------- 话题页

/** @param {Element|null|undefined} node */
const textOf = (node) =>
  /** @type {HTMLElement|null|undefined} */ (node)?.innerText?.trim() ||
  node?.textContent?.replace(/\s+/g, " ").trim() ||
  "";

/**
 * 回复是否是本账号发的：学习通只给自己的回复显示「删除」。
 * @param {Element} item
 */
export const isOwnReply = (item) =>
  Array.from(item.querySelectorAll(S.ownReplyAction)).some(
    (el) =>
      /^删除$/.test((el.textContent || "").trim()) ||
      /del/i.test(el.getAttribute("onclick") || "") ||
      /del/i.test(el.className || ""),
  );

/**
 * 读取话题页的回复列表（页面上最新的回复在最前面）。
 * @param {Document} doc
 * @returns {{text: string, own: boolean}[]}
 */
export const readReplies = (doc) =>
  Array.from(doc.querySelectorAll(S.replyItem)).map((item) => ({
    text: textOf(item.querySelector(S.replyContent)),
    own: isOwnReply(item),
  }));

/**
 * 这个话题是否已经回过：页面上有本账号的回复，或本机记录过。
 * @param {Document} doc
 * @param {Storage|null} storage
 */
export const alreadyReplied = (doc, storage) => {
  try {
    if (storage?.getItem(REPLIED_KEY + doc.location.pathname)) return true;
  } catch {
    // 无法读取本机记录时只看页面。
  }
  return readReplies(doc).some((reply) => reply.own);
};

/**
 * 话题标题与正文。
 * @param {Document} doc
 */
export const readTopic = (doc) => {
  const title = textOf(doc.querySelector(S.topicTitle));
  const body = textOf(doc.querySelector(S.topicBody));
  return { title: title || doc.title || "", body };
};

/**
 * 把 AI 的回答收成一条简短回帖：去掉多余空白，超长时在句号处截断。
 * @param {string} text
 */
export const shortReply = (text) => {
  const clean = String(text ?? "").replace(/\s+/g, " ").trim();
  if (clean.length <= AI_REPLY_MAX) return clean;
  const cut = clean.slice(0, AI_REPLY_MAX);
  const stop = Math.max(cut.lastIndexOf("。"), cut.lastIndexOf("！"), cut.lastIndexOf("？"));
  return stop >= 20 ? cut.slice(0, stop + 1) : cut;
};

/**
 * 话题下没有回复时，请「AI 设置」里的模型写一条简短回答（复用答题接口，按简答题提问）。
 * @param {{title: string, body: string}} topic
 * @returns {Promise<string>}
 */
export const askAiReply = async (topic) => {
  assert(invoke, "未检测到后端，无法让 AI 写回帖");
  const stem = [
    `课程讨论话题：${topic.title}`,
    topic.body && topic.body !== topic.title ? `话题内容：${topic.body}` : "",
    `请以学生身份写一条讨论回帖：简洁、切题、用中文，两三句话，不超过 ${AI_REPLY_MAX} 字；只写回帖正文。`,
  ]
    .filter(Boolean)
    .join("\n");
  const answers = await invoke("solve_questions", {
    payload: {
      entries: [
        {
          type: "question",
          data: { id: "1", kind: "简答题", stem, options: [], images: [] },
        },
      ],
      font: null,
      context: { title: topic.title },
      origin: "discuss",
    },
    allowPartial: false,
  });
  const reply = shortReply(answers?.[0]?.content ?? "");
  assert(reply, "AI 没有返回回帖内容");
  return reply;
};

/**
 * 决定回帖内容：有回复 → 原样复制最近一条别人的回复；没有 → AI 简短回答。
 * @param {Document} doc
 * @returns {Promise<{text: string, source: "copy" | "ai"}>}
 */
export const chooseReply = async (doc) => {
  const latest = readReplies(doc).find((reply) => !reply.own && reply.text);
  if (latest) return { text: latest.text, source: "copy" };
  return { text: await askAiReply(readTopic(doc)), source: "ai" };
};

/**
 * 填写并发表回帖，等待新回复出现。
 * @param {Document} doc
 * @param {string} text
 * @returns {Promise<boolean>} 是否看到了新回复。
 */
export const postReply = async (doc, text) => {
  const input = /** @type {HTMLTextAreaElement|null} */ (
    await wait.element(null, S.replyInput, doc, false)
  );
  assert(input, "未找到回复输入框");
  input.focus();
  input.value = text;
  for (const type of ["input", "keyup", "change"])
    input.dispatchEvent(new Event(type, { bubbles: true }));
  const button = /** @type {HTMLElement|null} */ (
    doc.querySelector(S.replyButton)
  );
  assert(button, "未找到发表回复按钮");
  const before = readReplies(doc).filter((reply) => reply.own).length;
  button.click();
  const posted = await wait.until(
    () =>
      readReplies(doc).filter((reply) => reply.own).length > before ||
      readReplies(doc).some((reply) => reply.text === text) ||
      null,
    10000,
    500,
  );
  return posted === true;
};

/**
 * 话题页入口（frame 脚本在每个页面调用；只处理本软件带标记打开的顶层话题页）。
 * @param {Window} [win]
 * @returns {Promise<"skipped" | "replied" | "posted-unconfirmed" | "failed" | "ignored">}
 */
export const runDiscussPage = async (win = window) => {
  // 1.2 (27)：没有 location / hash 的环境（测试桩、特殊 frame）直接忽略，不抛未处理的异常。
  const hash = win?.location?.hash;
  if (!win || win !== win.top || typeof hash !== "string" || !hash.includes(DISCUSS_MARKER))
    return "ignored";
  const doc = win.document;
  /** @type {"skipped" | "replied" | "posted-unconfirmed" | "failed"} */
  let outcome = "failed";
  try {
    await config.loadFromBackend();
    assert(config.autoDiscuss, "讨论任务点自动回帖未开启");
    if (doc.readyState === "loading")
      await new Promise((resolve) =>
        doc.addEventListener("DOMContentLoaded", resolve, { once: true }),
      );
    assert(
      await wait.until(() => doc.querySelector(S.replyInput), 15000),
      "话题页没有回复输入框",
    );
    // 回复列表由页面异步加载，稍等片刻。
    await wait.until(() => (doc.querySelector(S.replyItem) ? true : null), 6000);
    let storage = null;
    try {
      storage = win.localStorage;
    } catch {
      storage = null;
    }
    if (alreadyReplied(doc, storage)) {
      console.info("这个讨论话题已经回复过，不再重复回复");
      outcome = "skipped";
    } else {
      const { text, source } = await chooseReply(doc);
      console.info(
        source === "copy"
          ? "话题下已有回复，复制最近一条回复"
          : "话题下还没有回复，使用 AI 写的简短回答",
      );
      const posted = await postReply(doc, text);
      try {
        storage?.setItem(REPLIED_KEY + doc.location.pathname, String(Date.now()));
      } catch {
        // 记录失败不影响回帖。
      }
      outcome = posted ? "replied" : "posted-unconfirmed";
      if (!posted) console.warn("已点击发表，但没有看到新回复出现，请稍后在话题页核对");
    }
  } catch (error) {
    console.error("讨论任务点自动回帖失败", error);
    outcome = "failed";
  }
  await sleep(1500);
  try {
    await invoke?.("return_from_task");
  } catch (error) {
    console.error("讨论回帖后返回章节失败", error);
  }
  return outcome;
};

/** frame 脚本入口。 */
export function main() {
  void runDiscussPage();
}
