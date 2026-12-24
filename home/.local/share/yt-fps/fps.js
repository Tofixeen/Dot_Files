// In Low Power dwl lets programs draw 30 times a second, so half of a 60 fps
// video is decoded for nothing. Then tell YouTube that only up to 30 fps plays.
(() => {
  const KEY = "screen-fps-low";
  let low = false;
  try { low = localStorage.getItem(KEY) === "1"; } catch {}

  // The screen's real pace: the median of 60 frames, a busy moment does not count
  const measure = () => {
    const gaps = [];
    let last = 0;
    const step = t => {
      if (document.hidden) return;
      if (last) gaps.push(t - last);
      last = t;
      if (gaps.length < 60) return requestAnimationFrame(step);
      low = gaps.sort((a, b) => a - b)[30] > 28;
      try { localStorage.setItem(KEY, low ? "1" : "0"); } catch {}
    };
    requestAnimationFrame(step);
  };
  measure();
  document.addEventListener("yt-navigate-finish", measure);
  document.addEventListener("visibilitychange", () => document.hidden || measure());

  const fast = type => low && +(/framerate=(\d+)/.exec(type)?.[1] ?? 0) > 30;
  const supported = MediaSource.isTypeSupported;
  MediaSource.isTypeSupported = function (type) {
    return !fast(type) && supported.call(this, type);
  };
  const info = MediaCapabilities.prototype.decodingInfo;
  MediaCapabilities.prototype.decodingInfo = function (config) {
    if (low && config?.video?.framerate > 31)
      return Promise.resolve({ supported: false, smooth: false, powerEfficient: false, configuration: config });
    return info.call(this, config);
  };
})();
