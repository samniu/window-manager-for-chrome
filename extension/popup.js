// 点插件图标弹出的窗口列表。
// 列表来自 Mac 菜单栏小程序（汇总了所有资料的窗口）；没装或没运行小程序时，只列本资料的窗口，
// 插件自己就能切换（从商店只装了插件的用户就是这样用的）。

const $ = (id) => document.getElementById(id);
let rows = [];
let avatars = {}; // 资料目录 → 头像 data URL（小程序发来，和面板同一张图）
let shown = [];
let sel = 0;
let fromApp = false;

function textOf(r) {
  return [r.name, r.email, r.title, r.detail, r.profileDir].join(" ").toLowerCase();
}

function render() {
  const words = $("search").value.trim().toLowerCase().split(/\s+/).filter(Boolean);
  shown = rows.filter((r) => words.every((w) => textOf(r).includes(w)));
  if (sel >= shown.length) sel = Math.max(0, shown.length - 1);
  const list = $("list");
  list.textContent = "";
  shown.forEach((r, i) => {
    const row = document.createElement("div");
    row.className = "row" + (i === sel ? " sel" : "") + (r.kind === "window" ? "" : " dim");
    const color = /^#[0-9a-fA-F]{6}$/.test(r.color || "") ? r.color : "#888888";

    const bar = document.createElement("div");
    bar.className = "bar";
    bar.style.background = color;

    // 头像规则和面板一样：自定义表情 > Google 头像 > 首字；外圈是账号颜色。
    const badge = document.createElement("div");
    badge.className = "badge";
    badge.style.background = color + "2e";
    const avatar = !r.icon && r.profileDir ? avatars[r.profileDir] : "";
    if (r.icon) {
      const em = document.createElement("span");
      em.className = "emoji";
      em.textContent = r.icon;
      badge.appendChild(em);
    } else if (typeof avatar === "string" && avatar.startsWith("data:image/png;base64,")) {
      const img = document.createElement("img");
      img.src = avatar;
      img.alt = "";
      badge.appendChild(img);
    } else {
      const letter = document.createElement("span");
      letter.textContent = (r.name || "?").slice(0, 1).toUpperCase();
      letter.style.color = color;
      badge.appendChild(letter);
    }
    const ring = document.createElement("div");
    ring.className = "ring";
    ring.style.borderColor = color;
    badge.appendChild(ring);

    const who = document.createElement("div");
    who.className = "who";
    const name = document.createElement("div");
    name.className = "name";
    name.textContent = r.name || "";
    const email = document.createElement("div");
    email.className = "email";
    email.textContent = r.email || "";
    email.title = r.email || "";
    if (!r.email) email.style.display = "none";
    who.append(name, email);

    const what = document.createElement("div");
    what.className = "what";
    const title = document.createElement("div");
    title.className = "title";
    title.textContent = r.title || "";
    const detail = document.createElement("div");
    detail.className = "detail";
    detail.textContent = r.detail || "";
    if (!r.detail) detail.style.display = "none";
    what.append(title, detail);

    const key = document.createElement("div");
    key.className = "key";
    key.textContent = i < 9 ? `⌘${i + 1}` : "";

    row.append(bar, badge, who, what, key);
    row.addEventListener("click", () => activate(r));
    row.addEventListener("mousemove", () => {
      if (sel !== i) { sel = i; highlight(); }
    });
    list.appendChild(row);
  });
  $("empty").style.display = shown.length ? "none" : "block";
}

function highlight() {
  [...$("list").children].forEach((el, i) => el.classList.toggle("sel", i === sel));
  const el = $("list").children[sel];
  if (el) el.scrollIntoView({ block: "nearest" });
}

async function activate(r) {
  if (!r) return;
  if (fromApp) {
    await chrome.runtime.sendMessage({ type: "activateRow", rowId: r.id }).catch(() => {});
  } else if (typeof r.windowId === "number") {
    // 交给后台切换：最小化的窗口会还原成原来的样子再拉到最前。
    const res = await chrome.runtime.sendMessage({ type: "focusLocal", windowId: r.windowId }).catch(() => null);
    if (!res || !res.ok) await chrome.windows.update(r.windowId, { focused: true }).catch(() => {});
  }
  window.close();
}

$("search").addEventListener("input", () => { sel = 0; render(); });
document.addEventListener("keydown", (e) => {
  if (e.isComposing) return; // 中文输入法选字时不拦截
  if (e.metaKey && /^[1-9]$/.test(e.key)) {
    // ⌘1–9：直接切到第几行，和面板一样。
    activate(shown[Number(e.key) - 1]);
    e.preventDefault();
    return;
  }
  if (e.key === "ArrowDown") { sel = Math.min(sel + 1, shown.length - 1); highlight(); e.preventDefault(); }
  else if (e.key === "ArrowUp") { sel = Math.max(sel - 1, 0); highlight(); e.preventDefault(); }
  else if (e.key === "Enter") { activate(shown[sel]); e.preventDefault(); }
  else if (e.key === "Escape") { window.close(); }
});
$("opts").addEventListener("click", (e) => { e.preventDefault(); chrome.runtime.openOptionsPage(); });

// 底栏「请我喝杯咖啡」：在新标签页打开付款页（链接在 config.js），然后关掉弹出窗口。
if (typeof SUPPORT_CONFIG === "object" && SUPPORT_CONFIG.COFFEE_URL) {
  $("coffee").addEventListener("click", (e) => {
    e.preventDefault();
    chrome.tabs.create({ url: SUPPORT_CONFIG.COFFEE_URL });
    window.close();
  });
} else {
  $("coffee").style.visibility = "hidden";
}

// 底栏「隐私政策」：填了公开网址就打开它，没填就打开插件自带的 privacy.html。
$("privacy").addEventListener("click", (e) => {
  e.preventDefault();
  const pub = (typeof SUPPORT_CONFIG === "object" && SUPPORT_CONFIG.PRIVACY_URL) || "";
  const zh = (chrome.i18n.getUILanguage() || "").toLowerCase().startsWith("zh");
  const base = pub || chrome.runtime.getURL("privacy.html");
  chrome.tabs.create({ url: base.includes("#") ? base : base + (zh ? "#zh" : "#en") });
  window.close();
});

// 显示版本号：插件版本 + 小程序版本（两者不一样说明有一边没更新）。
async function showVersion() {
  const ext = chrome.runtime.getManifest().version;
  const st = await chrome.runtime.sendMessage({ type: "getStatus" }).catch(() => null);
  const app = st && st.appVersion ? st.appVersion : "";
  let text = `插件 v${ext}`;
  if (app && app !== ext) text += ` · 小程序 v${app}（版本不一致）`;
  else if (app) text = `v${ext}`;
  $("ver").textContent = text;
}

async function load() {
  const res = await chrome.runtime.sendMessage({ type: "listWindows" }).catch(() => null);
  if (res && res.ok) {
    fromApp = true;
    rows = res.rows || [];
    avatars = res.avatars || {};
    $("note").style.display = "none";
  } else {
    fromApp = false;
    rows = (res && res.localRows) || [];
    avatars = {};
    await showNote((res && res.reason) || "noApp");
  }
  render();
  await checkUnmatched();
  await showVersion();
}

// 没连上小程序时顶部的提示。没装小程序是正常用法，不是出错，所以语气平和，可以点「知道了」收起。
const NOTES = {
  appNotRunning: "Mac 小程序没在运行，先显示这个账号的窗口。打开「窗口管家 for Chrome」小程序，就能看到所有账号的窗口。",
  noResponse: "Mac 小程序暂时没有回应，先显示这个账号的窗口。",
  hostError: "和 Mac 小程序的连接出了问题，先显示这个账号的窗口。设置页里有详细信息。"
};

async function showNote(reason) {
  const note = $("note");
  note.textContent = "";
  if (reason !== "noApp") {
    note.textContent = NOTES[reason] || NOTES.noResponse;
    note.style.display = "block";
    return;
  }
  const { appTipDismissed } = await chrome.storage.local.get(["appTipDismissed"]);
  if (appTipDismissed) {
    note.style.display = "none";
    return;
  }
  const row = document.createElement("div");
  row.className = "tip-row";
  const text = document.createElement("div");
  text.className = "tip-text";
  text.textContent = "这里显示的是当前 Chrome 账号的窗口。装上 Mac 小程序「窗口管家 for Chrome」，就能看到所有账号的窗口，还能用 ⌃⌥Space 随时打开总览。";
  row.appendChild(text);
  const url = (typeof SUPPORT_CONFIG === "object" && SUPPORT_CONFIG.APP_DOWNLOAD_URL) || "";
  if (url) {
    const dl = document.createElement("a");
    dl.href = "#";
    dl.id = "getApp";
    dl.textContent = "下载 Mac 小程序";
    dl.addEventListener("click", (e) => {
      e.preventDefault();
      chrome.tabs.create({ url });
      window.close();
    });
    row.appendChild(dl);
  } else {
    // 还没有公开的下载地址：不放死链接，说明一下。
    const later = document.createElement("span");
    later.className = "later";
    later.textContent = "（Mac 小程序还没开放下载）";
    text.appendChild(later);
  }
  const ok = document.createElement("a");
  ok.href = "#";
  ok.className = "dismiss";
  ok.textContent = "知道了";
  ok.addEventListener("click", async (e) => {
    e.preventDefault();
    await chrome.storage.local.set({ appTipDismissed: true });
    note.style.display = "none";
  });
  row.appendChild(ok);
  note.appendChild(row);
  note.style.display = "block";
}

// 插件没认出自己属于哪个资料时（比如这个资料没登录 Chrome），直接在这里选一下。
async function checkUnmatched() {
  const st = await chrome.runtime.sendMessage({ type: "getStatus" }).catch(() => null);
  if (!st || !st.appConnected || st.profileDir || !Array.isArray(st.profiles) || !st.profiles.length) {
    $("pick").style.display = "none";
    return;
  }
  const sel = $("pickSel");
  sel.textContent = "";
  for (const p of st.profiles) {
    const o = document.createElement("option");
    o.value = p.dir;
    o.textContent = `${p.name}${p.email ? " · " + p.email : ""}`;
    sel.appendChild(o);
  }
  $("pick").style.display = "block";
}

$("pickSave").addEventListener("click", async () => {
  await chrome.storage.local.set({ manualProfileDir: $("pickSel").value });
  $("pick").style.display = "none";
  setTimeout(load, 600); // 等小程序重新识别后再刷新列表
});

load();
