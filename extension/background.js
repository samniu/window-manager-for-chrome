// 窗口管家 for Chrome · 资料内插件（后台 service worker）
//
// 作用：
//   0. 没装 Mac 小程序也能单独用：弹出列表只列本资料的窗口，点一下切过去（v1.0.1 起）。
//   1. 通过 Chrome 本地消息机制连到本机的 cwm-host，再由它转给菜单栏小程序。
//   2. 报告本资料的窗口：窗口 id、是否在前台、标签页数量、当前标签页标题。
//   3. 收到小程序的指令后把指定窗口切到最前面。
//   4. 按小程序给的名称和颜色设置工具栏图标的角标，方便一眼认出账号。
//
// 不读取、不保存任何密码；不发出任何网络请求，只和本机通信。
// 第二版要加的会话保存、场景组、闲置收起，可以在 handleHostMessage 里加新的 type。

const HOST_NAME = "com.cwm.host";
const PROTOCOL_VERSION = 1;

let port = null;
let connecting = false;
let reconnectDelay = 1000;
let sendTimer = null;

// 弹出窗口向小程序要列表时，等回复用。
const pendingLists = new Map();
let nextReqId = 1;

// 每个窗口最小化之前的状态（maximized / fullscreen / normal），还原时用。
const stateBeforeMinimize = new Map();

// 每个窗口最近一次到前台的时间，用来排序（只存在内存里）。
const lastFocusedAt = new Map();

// 给设置页看的状态。
const status = {
  hostConnected: false,
  appConnected: false,
  // 本地通信程序的情况：unknown（还没试过）/ ok / missing（没装 Mac 小程序：Chrome 说找不到或不允许）/ error（其他问题）
  hostState: "unknown",
  lastError: "",
  profileDir: "",
  label: "",
  color: "",
  email: "",
  profiles: [],
  appVersion: ""
};

function setStatus(patch) {
  Object.assign(status, patch);
  chrome.storage.session.set({ cwmStatus: status }).catch(() => {});
}

async function getIdentity() {
  try {
    const info = await chrome.identity.getProfileUserInfo({ accountStatus: "ANY" });
    return { email: info.email || "", gaiaId: info.id || "" };
  } catch (e) {
    return { email: "", gaiaId: "" };
  }
}

async function buildHello() {
  const ident = await getIdentity();
  const stored = await chrome.storage.local.get(["manualProfileDir"]);
  setStatus({ email: ident.email });
  return {
    type: "hello",
    version: PROTOCOL_VERSION,
    extensionId: chrome.runtime.id,
    email: ident.email,
    gaiaId: ident.gaiaId,
    manualProfileDir: stored.manualProfileDir || ""
  };
}

function hostOf(url) {
  try {
    const u = new URL(url);
    return u.protocol === "http:" || u.protocol === "https:" ? u.hostname : u.protocol.replace(":", "");
  } catch (e) {
    return "";
  }
}

async function buildState() {
  const wins = await chrome.windows.getAll({ populate: true, windowTypes: ["normal"] });
  const windows = wins
    .filter((w) => !w.incognito)
    .map((w) => {
      const tabs = w.tabs || [];
      const active = tabs.find((t) => t.active) || tabs[0];
      if (w.focused && !lastFocusedAt.has(w.id)) lastFocusedAt.set(w.id, Date.now());
      if (w.state && w.state !== "minimized") stateBeforeMinimize.set(w.id, w.state);
      return {
        id: w.id,
        focused: !!w.focused,
        state: w.state || "normal",
        tabCount: tabs.length,
        title: active ? active.title || "" : "",
        host: active ? hostOf(active.url || active.pendingUrl || "") : "",
        lastFocused: lastFocusedAt.get(w.id) || 0
      };
    });
  return { type: "state", windows };
}

function post(msg) {
  if (!port) return false;
  try {
    port.postMessage(msg);
    return true;
  } catch (e) {
    return false;
  }
}

// 窗口变化很频繁，合并 250 毫秒内的变化再发一次。
function scheduleSend() {
  if (sendTimer) clearTimeout(sendTimer);
  sendTimer = setTimeout(async () => {
    sendTimer = null;
    if (!port) return;
    post(await buildState());
  }, 250);
}

// 工具栏图标上的账号标记。默认（color）：图标前面那个窗口用账号颜色；
// 设置页可以改成文字角标（1–2 个字）或不标记（固定颜色的图标）。旧版的 "dot" 当作 color。
const BADGE_MODES = ["color", "text", "none"];
function applyStyle(label, color) {
  setStatus({ label: label || "", color: color || "" });
  const text = (label || "").trim();
  chrome.action.setTitle({ title: text ? `窗口管家 · ${text}` : "窗口管家" }).catch(() => {});
  renderActionMark().catch(() => {});
}

// Chrome 资料自带的颜色常常很浅，做标记时调深一点、饱和一点，在浅色和深色工具栏上都看得清。
function markColor(hex) {
  if (!/^#[0-9a-fA-F]{6}$/.test(hex || "")) return "#5b6cff";
  const r = parseInt(hex.slice(1, 3), 16) / 255;
  const g = parseInt(hex.slice(3, 5), 16) / 255;
  const b = parseInt(hex.slice(5, 7), 16) / 255;
  const max = Math.max(r, g, b), min = Math.min(r, g, b);
  let h = 0, s = 0;
  const l = (max + min) / 2;
  if (max !== min) {
    const d = max - min;
    s = l > 0.5 ? d / (2 - max - min) : d / (max + min);
    if (max === r) h = (g - b) / d + (g < b ? 6 : 0);
    else if (max === g) h = (b - r) / d + 2;
    else h = (r - g) / d + 4;
    h /= 6;
  }
  // 灰色（几乎没有色相）只加深，不硬加颜色。
  const sat = s < 0.08 ? s : Math.max(s, 0.7);
  const light = Math.min(Math.max(l, 0.38), 0.5);
  const q = light < 0.5 ? light * (1 + sat) : light + sat - light * sat;
  const p = 2 * light - q;
  const hue = (t) => {
    if (t < 0) t += 1;
    if (t > 1) t -= 1;
    if (t < 1 / 6) return p + (q - p) * 6 * t;
    if (t < 1 / 2) return q;
    if (t < 2 / 3) return p + (q - p) * (2 / 3 - t) * 6;
    return p;
  };
  const toHex = (x) => Math.round(x * 255).toString(16).padStart(2, "0");
  return "#" + toHex(hue(h + 1 / 3)) + toHex(hue(h)) + toHex(hue(h - 1 / 3));
}

// 文字角标只取 1–2 个字：中文取第 1 个字，英文取前 2 个字母。
function badgeText(label) {
  const text = (label || "").trim();
  if (!text) return "";
  const chars = [...text];
  if (/[㐀-鿿]/.test(chars[0])) return chars[0];
  const letters = chars.filter((c) => /[A-Za-z0-9]/.test(c));
  if (!letters.length) return chars[0];
  return (letters[0].toUpperCase() + (letters[1] || "").toLowerCase()).slice(0, 2);
}

// 画工具栏图标：两个叠放的线条窗口，和 assets/icon/gen.py 的设计一样（32×32 的坐标）。
// 默认是固定图标（后面蓝色、前面红色，就是 icons/ 里的图）；设置里选了「账号颜色」时，前面的窗口才换成账号颜色。
// 16 和 32 像素各按原尺寸画，不缩放图片，所以不糊。
const BACK_COLOR = "#5468ff";
const DEFAULT_ICON = { 16: "icons/icon16.png", 32: "icons/icon32.png" };
// 铺满整个图标位：每个窗口 25×21、圆角 5、线宽 4、实心标题栏 8 高，窗体内部用 30% 的同色填充。
const GLYPH = { w: 25, h: 21, r: 5, stroke: 4, title: 8, tint: 0.3, back: [0, 0], front: [7, 11], gap: 2.5 };

function drawWindow(ctx, x, y, color) {
  const g = GLYPH, h = g.stroke / 2;
  ctx.save();
  ctx.beginPath();
  ctx.roundRect(x, y, g.w, g.h, g.r);
  ctx.clip();
  ctx.fillStyle = color;
  ctx.globalAlpha = g.tint;
  ctx.fillRect(x, y, g.w, g.h);       // 淡色窗体
  ctx.globalAlpha = 1;
  ctx.fillRect(x, y, g.w, g.title);   // 实心标题栏
  ctx.restore();
  ctx.beginPath();
  ctx.roundRect(x + h, y + h, g.w - g.stroke, g.h - g.stroke, g.r - h);
  ctx.lineWidth = g.stroke;
  ctx.strokeStyle = color;
  ctx.stroke();
}

function glyphImage(size, frontColor) {
  const g = GLYPH;
  const canvas = new OffscreenCanvas(size, size);
  const ctx = canvas.getContext("2d");
  ctx.scale(size / 32, size / 32);
  drawWindow(ctx, g.back[0], g.back[1], BACK_COLOR);
  // 前面窗口四周留一圈空隙，两个窗口分得清
  ctx.globalCompositeOperation = "destination-out";
  ctx.beginPath();
  ctx.roundRect(g.front[0] - g.gap, g.front[1] - g.gap, g.w + 2 * g.gap, g.h + 2 * g.gap, g.r + g.gap);
  ctx.fill();
  ctx.globalCompositeOperation = "source-over";
  drawWindow(ctx, g.front[0], g.front[1], frontColor);
  return ctx.getImageData(0, 0, size, size);
}

async function renderActionMark() {
  const { badgeMode } = await chrome.storage.local.get(["badgeMode"]);
  // 默认（没选过）是固定图标；以前版本存的 "dot" 当作账号颜色。
  const mode = badgeMode === "dot" ? "color" : BADGE_MODES.includes(badgeMode) ? badgeMode : "none";
  const color = markColor(status.color);
  const known = Boolean(status.label || status.color);
  if (mode === "text" && known) {
    await chrome.action.setIcon({ path: DEFAULT_ICON });
    await chrome.action.setBadgeText({ text: badgeText(status.label) });
    await chrome.action.setBadgeBackgroundColor({ color });
    if (chrome.action.setBadgeTextColor) await chrome.action.setBadgeTextColor({ color: "#FFFFFF" });
    return;
  }
  await chrome.action.setBadgeText({ text: "" });
  if (mode === "color" && known) {
    try {
      await chrome.action.setIcon({ imageData: { 16: glyphImage(16, color), 32: glyphImage(32, color) } });
      return;
    } catch (e) {
      // 画不出来就用默认图标。
    }
  }
  await chrome.action.setIcon({ path: DEFAULT_ICON });
}

async function focusWindow(windowId) {
  try {
    // 缩在程序坞里的窗口先还原成原来的样子（全屏、最大化或普通），再拉到最前面。
    // 被隐藏、在别的桌面或显示器上的窗口，也都靠这一步拉到前台。
    const w = await chrome.windows.get(windowId);
    const update = { focused: true };
    if (w.state === "minimized") {
      const prev = stateBeforeMinimize.get(windowId);
      update.state = prev === "maximized" || prev === "fullscreen" ? prev : "normal";
    }
    await chrome.windows.update(windowId, update);
    lastFocusedAt.set(windowId, Date.now());
  } catch (e) {
    // 窗口可能刚被关掉，重新报告一次让小程序刷新。
    scheduleSend();
  }
}

async function handleHostMessage(msg) {
  if (!msg || typeof msg !== "object") return;
  switch (msg.type) {
    case "hostStatus":
      setStatus({ appConnected: !!msg.appConnected });
      if (msg.appConnected) {
        // 小程序刚连上（或重启过），把身份和窗口重新报一遍。
        post(await buildHello());
        post(await buildState());
      }
      break;
    case "welcome":
      setStatus({
        profileDir: msg.profileDir || "",
        profiles: Array.isArray(msg.profiles) ? msg.profiles : [],
        appVersion: msg.appVersion || ""
      });
      applyStyle(msg.label, msg.color);
      break;
    case "style":
      applyStyle(msg.label, msg.color);
      break;
    case "focus":
      if (typeof msg.windowId === "number") await focusWindow(msg.windowId);
      break;
    case "newWindow":
      try {
        await chrome.windows.create({ focused: true });
      } catch (e) {}
      break;
    case "list": {
      const pending = pendingLists.get(msg.reqId);
      if (pending) {
        pendingLists.delete(msg.reqId);
        pending(msg);
      }
      break;
    }
    case "requestState":
      post(await buildState());
      break;
    default:
      break;
  }
}

// Chrome 断开本地通信时给的英文原因。没装小程序时是这两种：
//   "Specified native messaging host not found."（没有登记文件）
//   "Access to the specified native messaging host is forbidden."（登记了，但没写这个插件的 ID，比如商店版）
function hostStateFor(err) {
  return /not found|forbidden/i.test(err || "") ? "missing" : "error";
}

async function connect() {
  if (port || connecting) return;
  connecting = true;
  try {
    port = chrome.runtime.connectNative(HOST_NAME);
  } catch (e) {
    port = null;
    connecting = false;
    const err = String(e && e.message ? e.message : e);
    setStatus({ hostConnected: false, appConnected: false, hostState: hostStateFor(err), lastError: err });
    scheduleReconnect(err);
    return;
  }
  port.onMessage.addListener((msg) => {
    reconnectDelay = 1000;
    if (status.hostState !== "ok") setStatus({ hostState: "ok" });
    handleHostMessage(msg);
  });
  port.onDisconnect.addListener(() => {
    const err = chrome.runtime.lastError ? chrome.runtime.lastError.message : "";
    port = null;
    setStatus({
      hostConnected: false,
      appConnected: false,
      hostState: hostStateFor(err),
      lastError: err || "本地通信已断开"
    });
    scheduleReconnect(err);
  });
  connecting = false;
  setStatus({ hostConnected: true, lastError: "" });
  post(await buildHello());
  post(await buildState());
}

function scheduleReconnect(err) {
  // 没装小程序是常态，不用频繁重试：交给下面每分钟一次的闹钟，装好后一分钟内自动连上。
  if (hostStateFor(err) === "missing") return;
  const delay = reconnectDelay;
  reconnectDelay = Math.min(reconnectDelay * 2, 30000);
  setTimeout(connect, delay);
}

// ---- 窗口和标签页事件 ----
chrome.windows.onCreated.addListener(scheduleSend);
chrome.windows.onRemoved.addListener((id) => {
  lastFocusedAt.delete(id);
  stateBeforeMinimize.delete(id);
  scheduleSend();
});
chrome.windows.onFocusChanged.addListener((id) => {
  if (id !== chrome.windows.WINDOW_ID_NONE) lastFocusedAt.set(id, Date.now());
  scheduleSend();
});
chrome.windows.onBoundsChanged?.addListener(scheduleSend);
chrome.tabs.onCreated.addListener(scheduleSend);
chrome.tabs.onRemoved.addListener(scheduleSend);
chrome.tabs.onActivated.addListener(scheduleSend);
chrome.tabs.onAttached.addListener(scheduleSend);
chrome.tabs.onDetached.addListener(scheduleSend);
chrome.tabs.onUpdated.addListener((tabId, change, tab) => {
  if (tab.active && (change.title !== undefined || change.url !== undefined || change.status === "complete")) {
    scheduleSend();
  }
});

// 设置页改了「对应的 Chrome 资料」后，重新打招呼。
chrome.storage.onChanged.addListener(async (changes, area) => {
  if (area === "local" && changes.manualProfileDir) {
    post(await buildHello());
  }
  if (area === "local" && changes.badgeMode) {
    renderActionMark().catch(() => {});
  }
});

// 小程序没连上时（包括根本没装），弹出窗口只列本资料的窗口，插件自己就能切换。
async function localRows() {
  const st = await buildState();
  const label = status.label || status.email || "当前资料";
  return st.windows.map((w) => ({
    id: "local#" + w.id,
    kind: "window",
    windowId: w.id,
    name: label,
    email: status.email || "",
    color: status.color || BACK_COLOR,
    icon: "",
    title: w.title || "新标签页",
    detail: `${w.tabCount} 个标签页` + (w.host ? ` · ${w.host}` : "") + (w.focused ? " · 当前窗口" : ""),
    isThisProfile: true
  }));
}

// 后台刚被唤醒时会马上去连本地通信，结果要过一小会儿才知道（没装小程序时 Chrome 会立刻断开）。
// 弹出窗口要列表时先等它有个结论，最多等 600 毫秒，免得给出错误的提示。
async function waitForHostVerdict() {
  for (let i = 0; i < 12; i++) {
    if (!port || status.hostState === "ok" || status.appConnected) return;
    await new Promise((r) => setTimeout(r, 50));
  }
}

async function listWindowsForPopup() {
  await waitForHostVerdict();
  if (!port || !status.appConnected) {
    // reason 给弹出窗口选提示语：noApp = 没装 Mac 小程序（商店用户的常态，不算出错）；
    // appNotRunning = 装了但没打开；hostError = 本地通信出了别的问题。
    let reason = "appNotRunning";
    if (!port) reason = status.hostState === "error" ? "hostError" : "noApp";
    return { ok: false, reason, detail: status.lastError || "", localRows: await localRows() };
  }
  const reqId = nextReqId++;
  const reply = await new Promise((resolve) => {
    pendingLists.set(reqId, resolve);
    post({ type: "listRequest", reqId });
    setTimeout(() => {
      if (pendingLists.has(reqId)) {
        pendingLists.delete(reqId);
        resolve(null);
      }
    }, 1500);
  });
  if (!reply || !Array.isArray(reply.rows)) {
    return { ok: false, reason: "noResponse", detail: "", localRows: await localRows() };
  }
  const avatars = reply.avatars && typeof reply.avatars === "object" ? reply.avatars : {};
  return { ok: true, rows: reply.rows, avatars };
}

chrome.runtime.onMessage.addListener((msg, sender, sendResponse) => {
  if (msg && msg.type === "listWindows") {
    listWindowsForPopup().then(sendResponse);
    return true; // 异步回复
  }
  if (msg && msg.type === "focusLocal") {
    // 不经过小程序，插件自己切窗口（最小化的会还原成原来的样子）。
    if (typeof msg.windowId === "number") {
      focusWindow(msg.windowId).then(() => sendResponse({ ok: true }));
      return true;
    }
    sendResponse({ ok: false });
    return false;
  }
  if (msg && msg.type === "activateRow") {
    sendResponse({ ok: post({ type: "activate", rowId: String(msg.rowId || "") }) });
    return false;
  }
  if (msg && msg.type === "getStatus") {
    sendResponse(status);
  } else if (msg && msg.type === "reconnect") {
    if (port) {
      try { port.disconnect(); } catch (e) {}
      port = null;
    }
    reconnectDelay = 1000;
    connect();
    sendResponse({ ok: true });
  }
  return false;
});

// 只要本地通信连着，Chrome 就会让这个后台一直运行；
// 闹钟只是保险：万一断开了，每分钟试着重连一次。
chrome.alarms.create("cwm-keepalive", { periodInMinutes: 1 });
chrome.alarms.onAlarm.addListener((a) => {
  if (a.name === "cwm-keepalive" && !port) connect();
});

chrome.runtime.onStartup.addListener(connect);
chrome.runtime.onInstalled.addListener(connect);
connect();
renderActionMark().catch(() => {}); // 先去掉旧版留下的文字角标，等认出资料后再画标记
