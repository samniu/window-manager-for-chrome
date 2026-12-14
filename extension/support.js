// 「请我喝杯咖啡」+「联系作者」+ 隐私政策链接
// 隐私政策网址：公开网址优先，没有就用插件自带的那份；中文界面直接跳到中文部分。
function privacyURL(publicURL) {
  const base = publicURL || chrome.runtime.getURL("privacy.html");
  const zh = (chrome.i18n.getUILanguage() || "").toLowerCase().startsWith("zh");
  return base.includes("#") ? base : base + (zh ? "#zh" : "#en");
}
// 用法：把 support.html 的内容放进设置页，先引用 config.js，最后引用这个文件。
// 插件的 _locales 里要合并 _locales_fragments 里的文案（data-i18n 会自动填充）。
(() => {
  const SUPPORT = SUPPORT_CONFIG; // 链接和邮箱在 config.js

  const $ = id => document.getElementById(id);
  const t = key => (chrome.i18n && chrome.i18n.getMessage(key)) || key;

  // 文案
  document.querySelectorAll("[data-i18n]").forEach(el => { if (!el.textContent) el.textContent = t(el.dataset.i18n); });

  // 咖啡：在新标签页打开 Stripe 付款页
  if (!SUPPORT.COFFEE_URL) $("skCoffeeCard").hidden = true;
  $("skCoffee").addEventListener("click", () => chrome.tabs.create({ url: SUPPORT.COFFEE_URL }));

  // 邮件：直接打开邮件程序，主题里带插件名和版本号
  $("skEmail").addEventListener("click", () => {
    const version = chrome.runtime.getManifest().version;
    const subject = encodeURIComponent(`${SUPPORT.APP_NAME} feedback (v${version})`);
    location.href = `mailto:${SUPPORT.CONTACT_EMAIL}?subject=${subject}`;
  });

  // 用网页邮箱的人点按钮可能没反应，所以点邮箱地址可以复制
  $("skEmailText").textContent = SUPPORT.CONTACT_EMAIL;
  $("skEmailText").title = t("clickToCopy");
  $("skEmailText").addEventListener("click", async () => {
    try {
      await navigator.clipboard.writeText(SUPPORT.CONTACT_EMAIL);
      $("skCopied").textContent = t("emailCopied");
      setTimeout(() => { $("skCopied").textContent = ""; }, 2500);
    } catch (e) { /* ignore */ }
  });

  // 𝕏 账号
  $("skX").textContent = "𝕏 @" + SUPPORT.X_HANDLE;
  $("skX").addEventListener("click", () => chrome.tabs.create({ url: "https://x.com/" + SUPPORT.X_HANDLE }));

  // 隐私政策：一直显示。填了 PRIVACY_URL 就打开公开网址，没填就打开插件自带的 privacy.html。
  $("skPrivacy").href = privacyURL(SUPPORT.PRIVACY_URL);
})();
