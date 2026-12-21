// uXueScript iOS 1.2 Beta (27): jsdom tests for the ported DeepSeek web adapter core
// (injected/deepseek-web/adapter-core, Nuwanda218 feat/nuwanda-web-solver, GPL-3.0).
// A minimal stand-in for the chat.deepseek.com chat page drives the real modules:
// fill the composer, click send, wait for the reply, extract it, and time out.
import { JSDOM } from "jsdom";
import { afterEach, describe, expect, it } from "vitest";
import { DeepSeekAdapter } from "@injected/deepseek-web/adapter-core/adapter.js";
import { extractFormalAnswer } from "@injected/deepseek-web/adapter-core/page/extract.js";
import { setComposerText } from "@injected/deepseek-web/adapter-core/page/composer.js";
import {
  getMainControl,
  mainControlState,
} from "@injected/deepseek-web/adapter-core/page/selectors.js";

const sessionId = "11111111-1111-4111-8111-111111111111";
const SEND = "M8.3125 0.980206 L1 1";
const STOP = "M2 4.88 L1 1";

/** @type {JSDOM[]} */
const pages = [];
afterEach(() => {
  for (const page of pages.splice(0)) page.window.close();
});

/**
 * One chat page. `reply` decides what the "server" does after a send:
 * a string = assistant answer after `delay` ms, null = never answers.
 * @param {{reply?: string|null, delay?: number}} [options]
 */
function chatPage({ reply = "[]", delay = 20 } = {}) {
  const dom = new JSDOM(
    `<!doctype html><body>
      <div class="ds-virtual-list"></div>
      <form>
        <textarea name="search"></textarea>
        <div class="ds-toggle-button" aria-pressed="false">深度思考</div>
        <div class="ds-toggle-button" aria-pressed="false">智能搜索</div>
        <div role="button" class="ds-button--circle ds-button--primary"><svg><path d="${SEND}"></path></svg></div>
      </form>
    </body>`,
    { url: `https://chat.deepseek.com/a/chat/s/${sessionId}` },
  );
  pages.push(dom);
  const { document } = dom.window;
  const list = /** @type {Element} */ (document.querySelector(".ds-virtual-list"));
  const composer = /** @type {HTMLTextAreaElement} */ (
    document.querySelector("textarea")
  );
  const button = /** @type {HTMLElement} */ (getMainControl(document));
  const path = /** @type {Element} */ (button.querySelector("path"));
  const inputs = [];
  let key = 0;
  // React-like: the page reads the value on `input`.
  composer.addEventListener("input", () => inputs.push(composer.value));
  button.addEventListener("click", () => {
    if (path.getAttribute("d") !== SEND) return;
    const text = composer.value;
    composer.value = "";
    const user = document.createElement("div");
    user.setAttribute("data-virtual-list-item-key", String(++key));
    user.innerHTML = `<div class="ds-message"><div class="ds-collapsible-text"></div></div>`;
    /** @type {Element} */ (user.querySelector(".ds-collapsible-text")).textContent = text;
    list.append(user);
    path.setAttribute("d", STOP);
    if (reply === null) return;
    dom.window.setTimeout(() => {
      const item = document.createElement("div");
      item.setAttribute("data-virtual-list-item-key", String(++key));
      item.innerHTML = `<div class="ds-message"><div class="ds-think-content">先想一想……</div><div class="ds-assistant-message-main-content"><pre><code class="language-json"></code></pre></div></div><div class="ds-flex"><span>复制</span></div>`;
      /** @type {Element} */ (item.querySelector("code")).textContent = reply;
      list.append(item);
      path.setAttribute("d", SEND);
    }, delay);
  });
  return { dom, document, composer, button, list, inputs };
}

/** @param {ReturnType<typeof chatPage>} page */
function adapterFor(page) {
  return new DeepSeekAdapter({
    document: page.document,
    window: /** @type {Window} */ (/** @type {unknown} */ (page.dom.window)),
    pollIntervalMs: 10,
    stabilityMs: 40,
  });
}

/** @param {string} text @param {number} [timeoutMs] */
function request(text, timeoutMs = 3000) {
  return {
    requestId: "ios:request:1",
    sessionId,
    parts: [{ type: "text", text }],
    options: { timeoutMs },
  };
}

describe("DeepSeek adapter core (ported)", () => {
  it("binds the open UUID chat session", async () => {
    const page = chatPage();
    const adapter = adapterFor(page);
    await adapter.initialize();
    expect(adapter.getSession()).toEqual({ id: sessionId });
    await adapter.dispose();
  });

  it("refuses a page without a chat session (login / new chat page)", async () => {
    const page = chatPage();
    page.dom.reconfigure({ url: "https://chat.deepseek.com/" });
    const adapter = adapterFor(page);
    await expect(adapter.initialize()).rejects.toMatchObject({
      code: "NOT_AUTHENTICATED",
    });
  });

  it("refuses to start while the composer still has text", async () => {
    const page = chatPage();
    page.composer.value = "用户自己的草稿";
    const adapter = adapterFor(page);
    await expect(adapter.initialize()).rejects.toMatchObject({
      code: "COMPOSER_NOT_EMPTY",
    });
  });

  it("fills the composer through the native value setter and fires input", () => {
    const page = chatPage();
    setComposerText(page.document, page.composer, "题目 1");
    expect(page.composer.value).toBe("题目 1");
    expect(page.inputs).toEqual(["题目 1"]);
  });

  it("sends, waits for the reply and extracts only the formal answer", async () => {
    const answer =
      '[{"index":"page_1","explanation":"光合作用发生在叶绿体","content":"A"}]';
    const page = chatPage({ reply: answer });
    const adapter = adapterFor(page);
    await adapter.initialize();
    const text = '你是答题助手。\n\n{"questions":[{"id":"page_1","kind":"单选题"}]}';
    const result = await adapter.generate(request(text));
    expect(result).toMatchObject({
      status: "completed",
      requestId: "ios:request:1",
      sessionId,
    });
    // The composer received exactly the prompt, then the page cleared it on send.
    expect(page.inputs).toEqual([text]);
    expect(page.composer.value).toBe("");
    // Code fence kept, thinking text and the operation bar left out.
    expect(result.content).toBe("```json\n" + answer + "\n```");
    expect(result.content).not.toContain("先想一想");
    expect(result.content).not.toContain("复制");
    await adapter.dispose();
  });

  it("times out once when DeepSeek never answers (no retry)", async () => {
    const page = chatPage({ reply: null });
    const adapter = adapterFor(page);
    await adapter.initialize();
    let clicks = 0;
    page.button.addEventListener("click", () => clicks++);
    const result = await adapter.generate(request("题目", 1000));
    expect(result.status).toBe("uncertain");
    expect(result.error.code).toBe("RESPONSE_TIMEOUT");
    expect(result.error.delivery).toBe("confirmed");
    expect(clicks).toBe(1);
    await adapter.dispose();
  });

  it("rejects a second request while one is active (one conversation at a time)", async () => {
    const page = chatPage({ reply: "[]", delay: 200 });
    const adapter = adapterFor(page);
    await adapter.initialize();
    const first = adapter.generate({ ...request("第一批"), requestId: "a" });
    const second = await adapter.generate({
      ...request("第二批"),
      requestId: "b",
    });
    expect(second).toMatchObject({ status: "failed", error: { code: "BUSY" } });
    expect(await first).toMatchObject({ status: "completed" });
    await adapter.dispose();
  });

  it("reads the send / stop control state from its icon", () => {
    const page = chatPage();
    expect(mainControlState(getMainControl(page.document))).toBe("send");
    page.button.querySelector("path")?.setAttribute("d", STOP);
    expect(mainControlState(getMainControl(page.document))).toBe("stop");
    page.button.classList.add("ds-button--disabled");
    expect(mainControlState(getMainControl(page.document))).toBe("disabled");
  });

  it("extracts markdown structure from a rendered reply", () => {
    const page = chatPage();
    const root = page.document.createElement("div");
    root.innerHTML =
      "<p>答案如下：</p><ul><li>第一题 A</li><li>第二题 B</li></ul><div class=\"ds-think-content\">隐藏</div><button>复制</button>";
    expect(extractFormalAnswer(root)).toBe("答案如下：\n\n- 第一题 A\n- 第二题 B");
  });
});
