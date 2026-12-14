// 设置页：显示连接状态，让用户手动指定本插件属于哪个 Chrome 资料。

const $ = (id) => document.getElementById(id);

// 没装 Mac 小程序时的说明（从商店只装了插件的用户会看到）。下载地址在 config.js 的 APP_DOWNLOAD_URL。
function renderNoApp(conn) {
  conn.className = "info";
  conn.textContent = "";
  const p1 = document.createElement("p");
  p1.textContent = "插件可以单独使用：点工具栏上的插件图标，能看到并切换当前这个 Chrome 账号的窗口。";
  const p2 = document.createElement("p");
  p2.textContent = "想一次看到所有 Chrome 账号的窗口，并用 ⌃⌥Space 快捷键随时打开总览，需要再装 Mac 菜单栏小程序「窗口管家 for Chrome」，装好后这里会自动连上。";
  const p3 = document.createElement("p");
  const url = (typeof SUPPORT_CONFIG === "object" && SUPPORT_CONFIG.APP_DOWNLOAD_URL) || "";
  if (url) {
    const a = document.createElement("a");
    a.href = url;
    a.target = "_blank";
    a.rel = "noopener";
    a.textContent = "下载 Mac 小程序";
    p3.appendChild(a);
  } else {
    p3.textContent = "Mac 小程序还没开放下载，开放后这里会放下载链接。";
  }
  conn.append(p1, p2, p3);
}

function render(st, manual, rebuildSelect) {
  const conn = $("conn");
  // 没装小程序（Chrome 说找不到或不允许本地通信）是正常情况，显示说明，不显示红字。
  const noApp = !st.appConnected && st.hostState === "missing";
  const checking = st.hostConnected && !st.appConnected && st.hostState !== "ok" && !noApp;
  for (const el of document.querySelectorAll(".appOnly")) el.hidden = noApp;
  $("badgeNeedsApp").hidden = !noApp;
  $("reconnect").textContent = noApp ? "重新检测" : "重新连接";
  const tech = $("tech");
  tech.hidden = !st.lastError || st.appConnected;
  tech.textContent = st.lastError ? `技术信息：${st.lastError}` : "";
  if (noApp) {
    renderNoApp(conn);
  } else if (checking) {
    conn.className = "";
    conn.textContent = "正在检测 Mac 小程序…";
  } else if (!st.hostConnected) {
    conn.className = "bad";
    conn.textContent = "和 Mac 小程序的本地通信出了问题。插件照样能切换当前账号的窗口。" +
      "如果装过小程序，重新运行一次 install.sh，再点「重新连接」。";
  } else if (!st.appConnected) {
    conn.className = "bad";
    conn.textContent = "本地通信已连上，但菜单栏小程序没在运行。打开「窗口管家 for Chrome」后会自动连上。";
  } else {
    conn.className = "ok";
    conn.textContent = "已连上菜单栏小程序。";
  }

  const ext = chrome.runtime.getManifest().version;
  $("version").textContent = `插件 v${ext}` + (st.appVersion ? ` · 小程序 v${st.appVersion}` +
    (st.appVersion !== ext ? "（版本不一致，有一边没更新）" : "") : "");

  $("email").textContent = st.email || (noApp ? "（这个资料没有登录 Chrome 账号）" : "（这个资料没有登录 Chrome 账号，自动识别可能失败）");

  const style = $("style");
  style.textContent = "";
  if (st.label) {
    const sw = document.createElement("span");
    sw.className = "swatch";
    sw.style.background = st.color || "#999";
    style.appendChild(sw);
    style.appendChild(document.createTextNode(st.label + (st.profileDir ? `（资料文件夹：${st.profileDir}）` : "")));
  } else {
    style.textContent = "还没识别出来";
  }

  if (!rebuildSelect) return;
  const sel = $("dir");
  sel.textContent = "";
  const auto = document.createElement("option");
  auto.value = "";
  auto.textContent = "自动识别";
  sel.appendChild(auto);
  const profiles = Array.isArray(st.profiles) ? st.profiles : [];
  for (const p of profiles) {
    const o = document.createElement("option");
    o.value = p.dir;
    o.textContent = `${p.name}${p.email ? " · " + p.email : ""}（${p.dir}）`;
    sel.appendChild(o);
  }
  if (manual && !profiles.some((p) => p.dir === manual)) {
    const o = document.createElement("option");
    o.value = manual;
    o.textContent = manual;
    sel.appendChild(o);
  }
  sel.value = manual || "";
}

async function refresh(rebuildSelect) {
  const st = await chrome.runtime.sendMessage({ type: "getStatus" }).catch(() => null);
  const { manualProfileDir } = await chrome.storage.local.get(["manualProfileDir"]);
  render(st || {}, manualProfileDir || "", rebuildSelect);
}

$("save").addEventListener("click", async () => {
  await chrome.storage.local.set({ manualProfileDir: $("dir").value });
  $("saved").textContent = "已保存";
  setTimeout(() => { $("saved").textContent = ""; refresh(true); }, 1200);
});

$("reconnect").addEventListener("click", async () => {
  await chrome.runtime.sendMessage({ type: "reconnect" }).catch(() => {});
  setTimeout(() => refresh(true), 800);
});

// 第一次打开时，后台可能还没收到资料列表，等它到了再补一次下拉框。
let selectFilled = false;
async function tick() {
  const st = await chrome.runtime.sendMessage({ type: "getStatus" }).catch(() => null);
  const hasProfiles = st && Array.isArray(st.profiles) && st.profiles.length > 0;
  const rebuild = !selectFilled || (hasProfiles && $("dir").options.length <= 1);
  if (hasProfiles) selectFilled = true;
  await refresh(rebuild || !selectFilled);
}
tick();
setInterval(tick, 3000);

// 工具栏图标上的账号标记：不标记（默认，固定蓝红图标）/ 文字角标 / 账号颜色。
async function loadBadgeMode() {
  const { badgeMode } = await chrome.storage.local.get(["badgeMode"]);
  const mode = badgeMode === "dot" ? "color" : ["color", "text", "none"].includes(badgeMode) ? badgeMode : "none";
  for (const input of document.querySelectorAll('input[name="badgeMode"]')) {
    input.checked = input.value === mode;
    input.addEventListener("change", () => {
      if (input.checked) chrome.storage.local.set({ badgeMode: input.value });
    });
  }
}
loadBadgeMode();
