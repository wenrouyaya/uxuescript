// 1.2 Beta (27): runs the iOS host's DeepSeek bridge scripts (dumped by the Swift test binary)
// against the REAL bundled adapter + bootstrap (ios/tools/build-injected.mjs output) in jsdom, on a
// minimal stand-in for the chat.deepseek.com chat page, and writes every raw answer for the Swift
// parser (`deepseek-web-tests parse <dir>`). Host-only (needs jsdom on NODE_PATH), see hosttest.sh.
//   node handshake.mjs <bundled Scripts dir> <dump dir>
import { readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { JSDOM } from "jsdom";

const [bundles, dir] = process.argv.slice(2);
const adapter = readFileSync(join(bundles, "deepseek-web-adapter.js"), "utf8");
const bootstrap = readFileSync(join(bundles, "deepseek-web-bootstrap.js"), "utf8");
const script = (name) => readFileSync(join(dir, `${name}.js`), "utf8");
const out = (name, value) => writeFileSync(join(dir, `${name}.out`), String(value ?? "null"));
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
const sessionA = "11111111-1111-4111-8111-111111111111";
const sessionB = "22222222-2222-4222-8222-222222222222";
const SEND = "M8.3125 0.980206 L1 1";
const STOP = "M2 4.88 L1 1";
const answer = '[{"index":"page_1","explanation":"x","content":"A"}]';

/** One page; `reply` false = DeepSeek never answers. */
function page(path, { reply = true } = {}) {
  const dom = new JSDOM(
    `<!doctype html><body><div class="ds-virtual-list"></div><form><textarea name="search"></textarea>
     <div class="ds-toggle-button" aria-pressed="false">深度思考</div>
     <div class="ds-toggle-button" aria-pressed="false">智能搜索</div>
     <div role="button" class="ds-button--circle ds-button--primary"><svg><path d="${SEND}"></path></svg></div></form></body>`,
    { url: `https://chat.deepseek.com${path}`, runScripts: "outside-only", pretendToBeVisual: true },
  );
  const { window } = dom;
  const { document } = window;
  window.localStorage.setItem("userToken", JSON.stringify({ value: "t", __version: "0" }));
  window.fetch = async () => ({
    ok: true,
    json: async () => ({ code: 0, data: { biz_code: 0, biz_data: { id: "u", token: "t" } } }),
  });
  const list = document.querySelector(".ds-virtual-list");
  const composer = document.querySelector("textarea");
  const button = document.querySelector('[role="button"]');
  const icon = button.querySelector("path");
  const sent = [];
  let key = 0;
  button.addEventListener("click", () => {
    if (icon.getAttribute("d") !== SEND) return;
    sent.push(composer.value);
    const user = document.createElement("div");
    user.setAttribute("data-virtual-list-item-key", String(++key));
    user.innerHTML = '<div class="ds-message"><div class="ds-collapsible-text"></div></div>';
    user.querySelector(".ds-collapsible-text").textContent = composer.value;
    composer.value = "";
    list.append(user);
    icon.setAttribute("d", STOP);
    if (!reply) return;
    window.setTimeout(() => {
      const item = document.createElement("div");
      item.setAttribute("data-virtual-list-item-key", String(++key));
      item.innerHTML =
        '<div class="ds-message"><div class="ds-assistant-message-main-content"><pre><code class="language-json"></code></pre></div></div><div class="ds-flex">复制</div>';
      item.querySelector("code").textContent = answer;
      list.append(item);
      icon.setAttribute("d", SEND);
    }, 300);
  });
  // The host's user script (document start) and its bootstrap evaluation after load.
  window.eval(
    `if (window.top === window && window.location.origin === 'https://chat.deepseek.com') {\n${adapter}\n}`,
  );
  window.eval(bootstrap);
  return { dom, window, sent, run: (name) => window.eval(script(name)) };
}

/** A → B → A: binding generation 2 on the first session, like a user switching chats. */
async function toGeneration2(p) {
  p.window.history.pushState({}, "", `/a/chat/s/${sessionB}`);
  await sleep(400);
  p.window.history.pushState({}, "", `/a/chat/s/${sessionA}`);
  for (let i = 0; i < 40; i++) {
    const snapshot = JSON.parse(p.run("snapshot"));
    if (snapshot.snapshot?.sessionState === "valid") return;
    await sleep(100);
  }
}

async function readUntilTerminal(p, limitMs) {
  const end = Date.now() + limitMs;
  let raw = "";
  while (Date.now() < end) {
    raw = p.run("read");
    if (!raw.includes('"kind":"pending"')) return raw;
    await sleep(200);
  }
  return raw;
}

// 1. A ready conversation: bind, snapshot, start, read (pending → terminal), ack, auth.
{
  const p = page(`/a/chat/s/${sessionA}`);
  out("bind", p.run("bind"));
  await toGeneration2(p);
  out("snapshot", p.run("snapshot"));
  out("start", p.run("start"));
  out("read-pending", p.run("read"));
  out("read-terminal", await readUntilTerminal(p, 8000));
  out("sent", p.sent[0]);
  out("ack", p.run("ack"));
  out("read-after-ack", p.run("read"));
  out("start-again", "{}");
  out("authStart", p.run("authStart"));
  await sleep(200);
  out("authRead", p.run("authRead"));
  p.window.close();
}

// 2. DeepSeek never answers: the adapter's own timeout (5 s in the dump), then quarantine.
{
  const p = page(`/a/chat/s/${sessionA}`, { reply: false });
  p.run("bind");
  await toGeneration2(p);
  p.run("start");
  out("timeout-terminal", await readUntilTerminal(p, 9000));
  p.run("ack");
  out("timeout-start-again", p.run("start"));
  p.window.close();
}

// 3. Home page (logged in, no conversation yet).
{
  const p = page("/");
  p.run("bind");
  await sleep(300);
  out("home-snapshot", p.run("snapshot"));
  out("home-start", p.run("start"));
  p.window.close();
}
console.log("handshake harness done");
