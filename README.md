# 窗口管家 for Chrome v1.0.2

**怎么看装的是哪个版本：** 菜单栏图标的菜单第一行、插件弹出列表右下角、插件设置页「版本」一栏、⌃⌥Space 面板底部。插件和小程序版本不一致时，插件弹窗和设置页会提示。

在 Mac 上一眼看到所有 Chrome 资料（账号）的窗口，按 ⌃⌥Space 搜索账号，回车就跳过去。

**只装插件也能用：** 从 Chrome 应用商店装上插件后，点插件图标就能列出并切换当前这个账号的窗口。想看到所有账号的窗口、用 ⌃⌥Space，再装下面的 Mac 小程序。

第一版只做两件事：**窗口总览**和**快速切换**。会话保存与恢复、场景组、闲置收起放在第二版。

## 它由三部分组成

| 部分 | 在哪 | 做什么 |
|---|---|---|
| 插件 | `extension/`，每个 Chrome 资料各加载一次 | 报告本资料的窗口、标签页数量、当前页面标题；收到指令时把窗口切到最前；工具栏图标上显示账号名称和颜色 |
| 菜单栏小程序 | `Sources/ChromeWindowManager/` | 汇总所有资料，显示总览面板，⌃⌥Space 快捷键，搜索，打开没开的资料，账号名称/颜色/图标设置 |
| 本地通信程序 | `Sources/CWMHost/`，打包在小程序里 | Chrome 用它和插件通信，它再把消息转给小程序 |

**隐私：** 不读取、不保存任何密码；不开网络端口，也不上传任何东西。所有数据只在你的 Mac 上：

- `~/Library/Application Support/ChromeWindowManager/`：你设的账号名称、颜色、图标，以及小程序和通信程序之间的本地连接文件。
- 小程序只读 Chrome 的 `Local State` 文件里的资料名、登录邮箱、资料颜色，用来显示；不碰 Cookie、密码、历史记录。

## 安装

需要：macOS 13 或更新、Google Chrome。

**推荐：预编译版（不需要 Xcode）**

1. 到 [Releases](https://github.com/samniu/window-manager-for-chrome/releases) 下载 `window-manager-mac-app-v1.0.2.zip`，双击解压（得到同名文件夹）。
2. 双击 `install.command`。小程序没有苹果签名，macOS 大概率会弹「无法验证开发者」并拒绝打开，这是正常的，按下面走：
   - 先双击一次（会被拦，这是为了让系统记住）。
   - 打开「系统设置 → 隐私与安全性」，拉到最下面「安全性」一节，会看到一行关于 `install.command` 被阻止的提示，点「仍要打开」，再输入开机密码确认。
   - 回到文件夹再双击 `install.command`，这次就能运行了。
   ![隐私与安全性里点「仍要打开」示意图](docs/gatekeeper-open-anyway.png)
   - 新版 macOS 右键「打开」不一定管用，以上面这条为准。会用终端的也可以运行 `xattr -dr com.apple.quarantine ~/Downloads/window-manager-mac-app-v1.0.2`（路径换成你解压出来的文件夹），再双击。
3. 在每个 Chrome 资料里从 Chrome 应用商店装插件「窗口管家 for Chrome」（每个资料一次）。

**自己编译（源码）**

需要 Xcode 或命令行工具（`xcode-select --install`）。在源码文件夹里运行 `./scripts/install.sh`，它会编译、把小程序放进 `~/Applications`、登记 Chrome 本地通信并启动。不需要管理员密码。插件也可以自己加载开发版：`chrome://extensions` 打开开发者模式，加载 `extension` 文件夹（ID 应为 `mokceildogloilhfpdihmfmmggmpfham`）。同一个资料里商店版和开发版只留一个。

检查连接：点插件图标 → 设置，点「重新连接」（没装时按钮显示「重新检测」），看到「已连上菜单栏小程序」就好了。

## 使用

- **⌃⌥Space**：打开总览面板。每行是一个窗口：账号颜色、名称、邮箱、当前页面标题、标签页数量。
  - 直接打字搜索：账号名、邮箱、资料名、页面标题都能搜，多个词用空格分开。
  - **回车**：跳到选中的窗口。默认选中第一行，所以「⌃⌥Space → 打几个字 → 回车」两步就到。
  - **↑ ↓** 或 **Tab** 选择，**⌘1–⌘9** 直接跳到第几行，**esc** 关闭。
  - 同一个账号有几个窗口时，最近用过的排在最前，回车就回到原来的窗口，不会新开。
  - 缩在程序坞里的、被 ⌘H 隐藏的、被别的程序挡住的、在别的桌面或别的显示器上的窗口，都算已打开：切换时会把它还原（原来是全屏或最大化就还原成全屏或最大化）并拉到最前面。
  - 只有这个账号确实没有窗口时，回车才会新开一个窗口。
  - 如果目标窗口在别的桌面（Space），而切换后屏幕没跟过去：打开「系统设置 → 桌面与程序坞」，在「调度中心」里打开「切换到某个应用程序时，会切换到包含该应用程序已打开窗口的空间」。
  - **每个资料都要装插件。** 没装插件的资料，小程序看不到它的窗口，列表里会写「这个资料还没装插件」，这时回车只能新开窗口。装上插件后就会直接跳到原来的窗口。
- **在 Chrome 里点插件图标**：弹出所有账号的窗口列表（别的资料的窗口也在里面），可以搜索，点一下或回车就切过去。小程序没装或没运行时，只列当前资料的窗口，照样能搜索和切换；顶部有一行说明，没装小程序时可以点「知道了」收起。
- **点菜单栏图标**：同样列出所有窗口，点一下就切过去。
- **菜单 →「账号标识设置…」**：给每个资料改显示名称、颜色、图标（一个表情或一个字）。会同步到插件图标的角标上。
- 用中文输入法打字时，方向键和回车先给输入法选字，不会误切换。

### 强烈建议：给每个资料设一个 Chrome 主题颜色

插件没法给窗口边框上色，但 Chrome 自带这个功能，而且效果最明显：在每个资料里点右上角头像 →「自定义资料」，或者「设置 → 外观 → 主题」，给每个资料选一个不同颜色。整个窗口框都会变色，再配上小程序里的同色标记，基本不会登错账号操作。

## 插件怎么知道自己属于哪个资料

插件读取这个资料登录 Chrome 的 Google 账号，小程序再拿它去和 `Local State` 里的资料对上。

如果某个资料**没有登录 Chrome**（只在网页里登录了 Gmail），就对不上，它的窗口会显示成「未识别的资料」，但仍然可以切换。解决办法：在这个资料里点插件图标，弹出列表顶部会问「这个资料还没认出来，它是：」，选一下点确定（也可以在插件「选项」里选）。

## 卸载

```
./scripts/uninstall.sh          # 删掉小程序和通信登记
./scripts/uninstall.sh --purge  # 连你设的名称、颜色一起删
```
然后在每个资料的 `chrome://extensions` 里移除插件。

## 想开机自动启动

「系统设置 → 通用 → 登录项」，点「+」，选 `~/Applications/ChromeWindowManager.app`。

## 想换快捷键

改 `Sources/ChromeWindowManager/App.swift` 里的 `hotKeyCode`、`hotKeyModifiers`、`hotKeyLabel`，再运行一次 `./scripts/install.sh`。

## 常见问题

- **插件选项里显示「本地通信没连上」**：确认运行过 `install.sh`；确认插件 ID 和 `~/Library/Application Support/Google/Chrome/NativeMessagingHosts/com.cwm.host.json` 里的一致；然后点「重新连接」，或者完全退出 Chrome（⌘Q）再打开。
- **显示「小程序没在运行」**：打开 `~/Applications` 里的 ChromeWindowManager（就是窗口管家 for Chrome，文件名没改）。
- **回车后跳到了 Chrome，但不是目标窗口**：在 `AppModel.swift` 的 `perform` 里把第二次切换的延迟 `0.15` 调大一点（比如 `0.3`）。
- **⌃⌥Space 没反应**：可能被别的程序占用了，启动时会弹提示；换一个快捷键即可。
- **只支持正式版 Google Chrome**。Chrome Beta、Canary、Chromium 的资料目录不同，第一版没做。

## 代码结构（给第二版留的位置）

- 插件 `extension/background.js` 的 `handleHostMessage` 里按 `type` 分发指令，第二版加 `saveSession`、`restoreSession`、`collapseWindow` 之类的指令就加在这里。
- 小程序 `AppModel.swift` 管所有资料、窗口和动作；会话和场景组的数据也放在 `~/Library/Application Support/ChromeWindowManager/` 下。
- 插件和小程序之间是一行一条 JSON 的简单协议，见 `background.js` 和 `AppModel.swift` 里的 `hello`、`state`、`welcome`、`style`、`focus`、`newWindow`。

## 更新记录

每次更新都会改版本号：根目录 `VERSION`、插件 `extension/manifest.json`、小程序（编译时从 `VERSION` 写入）三处一致，压缩包名也带版本号。

- **v1.0.1**：没装 Mac 小程序也能用插件（从商店只装了插件的用户就是这样）。
  - 弹出列表直接列出并切换当前账号的窗口，不再报错。顶部是一行平和的说明：装上 Mac 小程序能看到所有账号、能用 ⌃⌥Space；可以点「知道了」收起。
  - 设置页的「连接状态」：没装小程序时显示同样的说明，不再是红字报错；原始错误信息放在「重新检测」按钮下面的小字里，方便排查。只对装了小程序才有用的设置（显示名称、所属资料）这时先隐藏。
  - Mac 小程序的下载地址放在 `extension/config.js` 的 `APP_DOWNLOAD_URL`。现在还空着，插件里写的是「Mac 小程序还没开放下载」；填上网址后会变成「下载 Mac 小程序」链接。
  - 没装小程序时，插件不再每隔几秒重试连接，改成每分钟悄悄检测一次；装好小程序后一分钟内自动连上。
  - `scripts/install.sh` 直接写好了商店版插件 ID `pagebdbiijpkdldcijelmehiekapblii` 和开发版 ID，两种装法都能连上小程序，不用再带参数。
  - 插件简介改成：单独能管当前账号的窗口，跨账号要装 Mac 小程序。商店长介绍的中英文在 `docs/store-listing.md`。

- **v1.0.0（第一个公开版本，上架 Chrome 应用商店）**：正式版本号从 1.0.0 开始。下面 v1.5.0 及更早的都是内部测试版。
  - 工具栏图标：两个线条窗口，后面蓝色、前面红色，铺满整个图标位，和旁边插件的方块图标一样大（每个窗口 25×21、线宽 4）。前面窗口四周留一圈空隙。工具栏图标默认固定蓝红；想按账号变色，可以在插件设置里选「前面的窗口换成账号颜色」。应用图标、商店图标（四周按商店要求留白）、Stripe 商品图一起换成这套。
  - 「请我喝杯咖啡」换成本插件自己的 Stripe 付款页（3.99 美元），插件和小程序里都换了。
  - 隐私政策发布在 https://samniu.github.io/window-manager-for-chrome/privacy.html ，网址在 `extension/config.js` 的 `PRIVACY_URL`。设置页底部和弹出窗口底栏一直有「隐私政策」链接，打开这个网址（中文界面跳到中文部分）；`PRIVACY_URL` 留空时打开插件自带的 `extension/privacy.html`。上架时商店里的隐私政策网址也填这个。隐私政策源文件是 `docs/privacy-policy.html`，改了以后运行 `python3 docs/make_privacy.py` 同步到插件里。
  - 另出一个只含插件、去掉 `key` 的压缩包，用来上传 Chrome 应用商店。商店会给插件一个新 ID，上架后运行 `./scripts/install.sh mokceildogloilhfpdihmfmmggmpfham 商店ID`，商店版就能连上小程序。
- **v1.5.0**：改名。英文名 **Window Manager for Chrome**，中文名 **窗口管家 for Chrome**（Chrome 应用商店规定第三方插件名不能以 "Chrome" 开头）。插件名按浏览器语言显示（`_locales` 里的 `appName`），设置页卡片文案、菜单栏菜单、面板、提示框和隐私政策草稿都换成新名字。插件 ID、本地通信名、小程序文件名 ChromeWindowManager.app 和项目文件夹名都没变，直接覆盖安装就行。
- **v1.4.9**：点插件图标弹出的窗口列表和 ⌃⌥Space 面板，底栏中间都加了「☕ 请我喝杯咖啡」，点一下打开付款页；弹出窗口底栏右边的「设置」换成齿轮。设置页的咖啡和联系作者卡片照旧。付款链接、邮箱这些现在统一放在 `extension/config.js`（小程序那边在 `ChromeProfiles.swift` 的 `AppInfo.coffeeURL`）。
- **v1.4.8**：工具栏图标放大加粗：两个窗口铺满整个图标位，线条从 2.5 加粗到 3.5，窗体里加了同色淡填充，和旁边别家插件的图标一样大、一样醒目。插件图标、应用图标和隐私政策草稿里的图标一起换了。
- **v1.4.7**：插件设置页加了「请我喝杯咖啡」（打开 Stripe 付款页）和「联系作者」（邮件、𝕏）两张卡片，中英文文案在 `extension/_locales/`。付款链接、邮箱、𝕏 账号和隐私政策网址原来在 `extension/support.js` 最上面（v1.4.9 起移到 `extension/config.js`）。隐私政策草稿当时在 `docs/privacy-policy-draft.html`（v1.0.0 起改为 `docs/privacy-policy.html`，并做进插件）。
- **v1.4.6**：换成更简洁的新图标：两个叠放的彩色线条窗口。插件工具栏图标前面那个窗口自动用当前账号的颜色（不再有小圆点），应用图标也换了；菜单栏图标仍是黑白的。插件设置页可以改成文字角标或不标记。图标源文件和生成脚本在 `assets/icon/`（menubar.svg 是菜单栏图标）。
- **v1.4.5**：工具栏图标上的小圆点在 16 像素和 Retina 32 像素下各自按原尺寸画，边缘对齐整像素，不再发糊。
- **v1.4.4**：插件工具栏图标去掉了灰色的文字角标（比如「Pers」），改成图标右下角一个账号颜色的小圆点，颜色调深了一些更清楚；想要文字角标或什么都不显示，可以在插件设置页「工具栏图标上的账号标记」里改。
- **v1.4.3**：安装脚本等旧小程序完全退出后再启动，启动失败会自动重试（修好 `-600` 报错）。
- **v1.4.2**：修好安装脚本最后一步报错（`APP：unbound variable`），之前编译成功但没装进「应用程序」。
- **v1.4.1**：插件弹窗和 ⌃⌥Space 面板显示统一：同样的头像、颜色、顺序和文字，弹窗里也有 ⌘1–9；长文字（邮箱、标题）换行显示最多两行，不再截成「…」；没装插件的提示缩短成「未装插件 · 回车新开窗口」；换了新图标（插件、菜单栏、应用都换了，图标源文件在 `assets/icon/`）。
- **v1.4.0**：版本号显示在菜单栏菜单、插件弹窗、插件设置页、总览面板和安装脚本里；插件和小程序版本不一致时会提示。
- **v1.3.0**：缩在程序坞、被 ⌘H 隐藏、被别的程序挡住、在别的桌面或显示器上的窗口，切换时也会还原并拉到最前面（原来全屏或最大化的还原成原样）。
- **v1.2.0**：切到别的资料时先回到它原来的窗口（最近用过的排第一），只有真的没有窗口才新开；没装插件的资料会在列表里标出来；插件认不出资料时，在弹窗里直接选。
- **v1.1.0**：点插件图标弹出所有账号的窗口列表，可搜索，点一下切换。快捷键改成 ⌃⌥Space。
- **v1.0.0**：第一版：菜单栏小程序、总览面板、每个资料的插件、账号名称和颜色设置。

## Need a custom Chrome extension?

I built Window Manager for Chrome myself, from the extension to the encrypted relay. If you need an extension for your own workflow, or an existing one fixed or moved to Manifest V3, you can hire me on Fiverr: https://www.fiverr.com/samniu_data/build-a-custom-chrome-extension-for-you
