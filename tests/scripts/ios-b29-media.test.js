// uXueScript iOS 1.2 Beta (29)：倍速锁定（defaultPlaybackRate + ratechange 改回）、视频最后一秒收尾、
// 无任务点标记的测验只作答提交一次、互动题日志与弹窗不含答案。
import { afterEach, describe, expect, it, vi } from "vitest";
import { applySpeed } from "@injected/chaoxing/course/chapter/tasks/media.js";
import { watchStuckEnd } from "@injected/chaoxing/course/chapter/tasks/video.js";
import { handleUnmarkedQuiz } from "@injected/chaoxing/course/chapter/tasks/quiz.js";
import { handleInteractiveQuiz } from "@injected/chaoxing/course/chapter/tasks/interactive.js";
import { config } from "@injected/chaoxing/runtime.js";
import { wait } from "@injected/utils/async.js";
import { answerPage } from "@injected/chaoxing/questions/page.js";
import { confirm } from "@injected/utils/backend.js";

vi.mock("@injected/chaoxing/questions/page.js", () => ({
  answerPage: vi.fn(),
  finishAutoFill: vi.fn(),
  lastFilled: [],
}));
vi.mock("@injected/utils/backend.js", () => ({ confirm: vi.fn() }));

afterEach(() => {
  vi.useRealTimers();
  vi.restoreAllMocks();
  vi.unstubAllGlobals();
  vi.clearAllMocks();
  document.body.innerHTML = "";
});

const native = Object.getOwnPropertyDescriptor(
  HTMLMediaElement.prototype,
  "playbackRate",
);

describe("speed lock", () => {
  it("keeps the user's rate, sets the default rate and restores after a native reset", () => {
    const video = document.createElement("video");
    applySpeed(video, 1.5);
    expect(video.playbackRate).toBe(1.5);
    expect(native.get.call(video)).toBe(1.5);
    expect(video.defaultPlaybackRate).toBe(1.5);
    video.playbackRate = 1;
    expect(video.playbackRate).toBe(1.5);
    expect(native.get.call(video)).toBe(1.5);
    native.set.call(video, 1);
    video.dispatchEvent(new Event("ratechange"));
    expect(native.get.call(video)).toBe(1.5);
    native.set.call(video, 1);
    video.dispatchEvent(new Event("loadedmetadata"));
    expect(native.get.call(video)).toBe(1.5);
  });
  it("a second call updates the target without stacking listeners", () => {
    const video = document.createElement("video");
    const add = vi.spyOn(video, "addEventListener");
    applySpeed(video, 2);
    applySpeed(video, 1.5);
    expect(add).toHaveBeenCalledTimes(2);
    expect(video.playbackRate).toBe(1.5);
    native.set.call(video, 1);
    video.dispatchEvent(new Event("ratechange"));
    expect(native.get.call(video)).toBe(1.5);
  });
  it("stops correcting after 20 fights within 10 s and logs it", () => {
    const warn = vi.spyOn(console, "warn").mockImplementation(() => {});
    const video = document.createElement("video");
    applySpeed(video, 2);
    for (let i = 0; i < 25; i++) {
      native.set.call(video, 1);
      video.dispatchEvent(new Event("ratechange"));
    }
    expect(native.get.call(video)).toBe(1);
    expect(warn).toHaveBeenCalledOnce();
    expect(String(warn.mock.calls[0][0])).toContain("停止纠正");
    expect(video.playbackRate).toBe(2);
  });
});

/** @param {{time: number, duration: number}} state */
const fakeVideo = (state) => {
  const video = document.createElement("video");
  document.body.appendChild(video);
  const seek = vi.fn((value) => {
    state.time = value;
  });
  const play = vi.fn(() => Promise.resolve());
  Object.defineProperties(video, {
    currentTime: { get: () => state.time, set: seek },
    duration: { get: () => state.duration },
    ended: { get: () => !!state.ended },
    play: { value: play },
  });
  return { video, seek, play };
};

describe("video stuck on its last second", () => {
  it("nudges to the end once after 10 s without progress", async () => {
    vi.useFakeTimers();
    vi.spyOn(console, "warn").mockImplementation(() => {});
    const state = { time: 99.4, duration: 100 };
    const { video, seek, play } = fakeVideo(state);
    watchStuckEnd(video, () => false);
    await vi.advanceTimersByTimeAsync(9000);
    expect(seek).not.toHaveBeenCalled();
    await vi.advanceTimersByTimeAsync(3000);
    expect(seek).toHaveBeenCalledExactlyOnceWith(100);
    expect(play).toHaveBeenCalledOnce();
    state.time = 99.9;
    await vi.advanceTimersByTimeAsync(60000);
    expect(seek).toHaveBeenCalledOnce();
  });
  it("never skips a video more than 1 s from the end", async () => {
    vi.useFakeTimers();
    const state = { time: 95, duration: 100 };
    const { video, seek } = fakeVideo(state);
    watchStuckEnd(video, () => false);
    await vi.advanceTimersByTimeAsync(120000);
    expect(seek).not.toHaveBeenCalled();
  });
  it("waits while the position still moves, and while a quiz is shown", async () => {
    vi.useFakeTimers();
    const state = { time: 99.1, duration: 100 };
    const { video, seek } = fakeVideo(state);
    let blocked = true;
    watchStuckEnd(
      video,
      () => false,
      () => blocked,
    );
    for (let i = 0; i < 20; i++) {
      state.time += 0.01;
      await vi.advanceTimersByTimeAsync(1000);
    }
    await vi.advanceTimersByTimeAsync(30000);
    expect(seek).not.toHaveBeenCalled();
    blocked = false;
    vi.spyOn(console, "warn").mockImplementation(() => {});
    await vi.advanceTimersByTimeAsync(12000);
    expect(seek).toHaveBeenCalledOnce();
  });
  it("stops when the task point completes or the video ends", async () => {
    vi.useFakeTimers();
    const state = { time: 99.5, duration: 100 };
    const { video, seek } = fakeVideo(state);
    let done = false;
    watchStuckEnd(video, () => done);
    await vi.advanceTimersByTimeAsync(5000);
    done = true;
    await vi.advanceTimersByTimeAsync(30000);
    expect(seek).not.toHaveBeenCalled();
    const other = fakeVideo({ time: 99.5, duration: 100, ended: true });
    watchStuckEnd(other.video, () => false);
    await vi.advanceTimersByTimeAsync(30000);
    expect(other.seek).not.toHaveBeenCalled();
  });
  it("ignores an unknown duration", async () => {
    vi.useFakeTimers();
    const state = { time: 0, duration: NaN };
    const { video, seek } = fakeVideo(state);
    watchStuckEnd(video, () => false);
    await vi.advanceTimersByTimeAsync(60000);
    expect(seek).not.toHaveBeenCalled();
  });
});

const quizPage = (open) => {
  const doc = document.implementation.createHTMLDocument();
  doc.body.innerHTML = `<div class="singleQuesId"><div class="newZy_TItle">单选题</div>
    <span data="A" class="num_option check_answer"></span><span data="B" class="num_option"></span></div>
    ${open ? '<a class="btnSubmit"></a>' : ""}`;
  return doc;
};

describe("unmarked quiz: answer and submit once", () => {
  const setup = (page) => {
    const taskDoc = document.implementation.createHTMLDocument();
    document.body.innerHTML =
      '<div id="workpop" style="display:none"><div id="popcontent"></div><a id="popok"></a></div>';
    const modal = document.querySelector("#workpop");
    const clicks = [];
    page.querySelector(".btnSubmit")?.addEventListener("click", () => {
      clicks.push("submit");
      modal.setAttribute("style", "display:block");
    });
    document.querySelector("#popok").addEventListener("click", () => {
      modal.setAttribute("style", "display:none");
    });
    vi.spyOn(wait, "iframeDoc").mockResolvedValue(page);
    vi.spyOn(wait, "element").mockImplementation(async (_a, selector, root) =>
      root.querySelector(selector),
    );
    vi.spyOn(wait, "until").mockImplementation(async (getter) => {
      for (let i = 0; i < 10; i++) {
        const value = await getter();
        if (value) return value;
      }
      return null;
    });
    Object.assign(config, {
      debugTaskTypes: [],
      switchingCd: null,
      reviewBeforeSubmit: false,
    });
    vi.mocked(answerPage).mockResolvedValue([]);
    return { run: () => handleUnmarkedQuiz(taskDoc), clicks };
  };
  it("answers and submits once", async () => {
    const page = quizPage(true);
    const flow = setup(page);
    await flow.run();
    expect(answerPage).toHaveBeenCalledExactlyOnceWith(
      page,
      expect.any(Object),
      false,
      false,
    );
    expect(flow.clicks).toEqual(["submit"]);
  });
  it("skips a quiz that was already submitted", async () => {
    const flow = setup(quizPage(false));
    vi.spyOn(console, "info").mockImplementation(() => {});
    await flow.run();
    expect(answerPage).not.toHaveBeenCalled();
  });
  it("does not submit when a question was skipped", async () => {
    const flow = setup(quizPage(true));
    vi.mocked(answerPage).mockResolvedValue(["3（答案未通过自查）"]);
    await expect(flow.run()).rejects.toThrow("停止提交");
    expect(flow.clicks).toEqual([]);
  });
});

describe("interactive quiz logs and popups carry no answers", () => {
  it("failure popup lists count, ids and reason, not the Ext snapshot", async () => {
    const fetch = vi.fn(async () => ({
      ok: true,
      json: async () => ({ isRight: false }),
    }));
    vi.stubGlobal("fetch", fetch);
    Object.assign(config, { switchingCd: null });
    const logs = [];
    for (const level of ["info", "warn", "error"])
      vi.spyOn(console, level).mockImplementation((...args) =>
        logs.push(JSON.stringify(args)),
      );
    vi.mocked(confirm).mockResolvedValue(true);
    const timeline = document.createElement("div");
    timeline.id = "tl";
    document.body.appendChild(timeline);
    const video = document.createElement("video");
    const datas = [
      {
        resourceId: 7,
        questionType: "单选题",
        description: "题干",
        memberinfo: "m",
        options: [{ name: "A" }, { name: "B" }],
      },
      {
        resourceId: 8,
        answerContent: "SECRET-ANSWER",
        description: "题干2",
        options: [{ name: "A" }],
      },
    ];
    await expect(
      handleInteractiveQuiz(timeline, video, datas, "https://example.com/v"),
    ).rejects.toThrow("候选数：2");
    const message = String(vi.mocked(confirm).mock.calls[0][0]);
    expect(message).toContain("共 2 道");
    expect(message).toContain("7、8");
    expect(message).toContain("未填写、未提交");
    expect(message).not.toContain("SECRET-ANSWER");
    expect(message).not.toContain("quizDatas");
    expect(logs.join("\n")).not.toContain("SECRET-ANSWER");
    expect(logs.join("\n")).not.toContain("answerContent");
  });
});
