/** 降低并保持媒体音量。
 * @param {HTMLMediaElement} videoEl 音视频元素。
 * @returns {void}
 */
export const muteVideo = (videoEl) => {
  const apply = () => {
    // macOS WebView 最小化时，实测静音或零音量会卡住视频；此音量可继续播放。
    if (videoEl.volume !== 0.0001) videoEl.volume = 0.0001;
  };
  videoEl.addEventListener("volumechange", apply);
  apply();
};

/** 元素自身原型链上的原生 playbackRate 读写（跳过实例上的锁定属性；任务点在 iframe 里，
 * 用元素所在页面的原型）。
 * @param {HTMLMediaElement} el
 * @returns {PropertyDescriptor | undefined}
 */
const nativeRateOf = (el) => {
  for (let p = Object.getPrototypeOf(el); p; p = Object.getPrototypeOf(p)) {
    const descriptor = Object.getOwnPropertyDescriptor(p, "playbackRate");
    if (descriptor) return descriptor;
  }
  return undefined;
};

/** 每个媒体元素当前锁定的倍速（重复调用只更新目标，不重复挂监听）。 */
const lockedRates = new WeakMap();

/** 10 秒内最多纠正这么多次，防止与播放器互相改写形成拉锯。 */
const MAX_RESTORES = 20;
const RESTORE_WINDOW_MS = 10000;

/** 设置并锁定媒体播放倍速。
 * uXueScript iOS 1.2 Beta (29)：在原有锁定（实例属性读到的始终是目标倍速、页面写入无效）之外，
 * 同时设置 defaultPlaybackRate，并在 ratechange / loadedmetadata 时把真实倍速改回目标
 * （思路来自 a-LtrIa/uxuescript4UCAS a592911，GPL-3.0；未采用其默认 2 倍速）。
 * 播放器重新加载媒体时真实倍速会回到 defaultPlaybackRate，以前读到的是目标值而实际是 1x。
 * 倍速只取调用方传入的用户设置，从不自行更改。
 * @param {HTMLMediaElement} videoEl 音视频元素。
 * @param {number} targetRate 目标倍速。
 * @returns {void}
 */
export const applySpeed = (videoEl, targetRate) => {
  const known = lockedRates.has(videoEl);
  const nativeRate = nativeRateOf(videoEl);
  lockedRates.set(videoEl, targetRate);
  /** @type {number[]} */
  const restores = [];
  let gaveUp = false;
  const readNative = () =>
    nativeRate?.get ? nativeRate.get.call(videoEl) : videoEl.playbackRate;
  const restore = () => {
    const rate = lockedRates.get(videoEl);
    if (rate == null) return;
    try {
      if (videoEl.defaultPlaybackRate !== rate)
        videoEl.defaultPlaybackRate = rate;
    } catch {
      // 个别媒体元素不允许设置 defaultPlaybackRate，忽略。
    }
    if (readNative() === rate || gaveUp) return;
    const now = Date.now();
    while (restores.length && now - restores[0] > RESTORE_WINDOW_MS)
      restores.shift();
    if (restores.length >= MAX_RESTORES) {
      gaveUp = true;
      console.warn(`倍速被反复改回，停止纠正（仍按 ${rate}x 锁定）`);
      return;
    }
    restores.push(now);
    if (nativeRate?.set) nativeRate.set.call(videoEl, rate);
  };
  if (nativeRate?.set) nativeRate.set.call(videoEl, targetRate);
  else videoEl.playbackRate = targetRate;
  Object.defineProperty(videoEl, "playbackRate", {
    get: () => lockedRates.get(videoEl) ?? targetRate,
    set: () => {},
    configurable: true,
  });
  restore();
  if (known) return;
  videoEl.addEventListener("ratechange", restore);
  videoEl.addEventListener("loadedmetadata", restore);
};
