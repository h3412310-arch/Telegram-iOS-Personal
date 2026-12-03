# 受控外观工具：父级接线契约

> **整合状态更新**：下文保留独立模块交付时的基线说明；现已在主 integration 基线 `35e3b01e3967164037377d0c9be439568ffd2fee` 上 cherry-pick 一次，并逐 hunk 将两份 patch 合入真实宿主和聊天控制器（保留既有 readonly grant/owner/generation/Minis）。不要重复 apply。完整当前状态以 `FROZEN-INTEGRATION.md` 为准。当前本地命令流已接线；模型驱动 typed registry/dispatcher **尚未实现**。另外 find-only 已强化为能力层独立 `.findThemes` scope，不能升级 apply。停止/离开清理旧按钮，持久快照仍可通过显式撤销命令恢复。未执行 Apple 编译或 XCTest。

## 交付边界

基线 `c0458b693d31b374cc8bb8bc2d8fb4ca5d8ad8d0`，分支 `agent/appearance-tools`，独立 worktree `appearance-tools`。没有改 integration、readonly-tools 或任何 agent-tool-loop 工作树，没有修改 CI/审计、推送、启动 workflow、产出 IPA 或改变设备当前外观。

这是独立 typed capability + 真实 Telegram 原生后端 + **直接用户命令的本地任务桥** + 两份精确宿主/UI接线 patch，不是整个模型工具循环。新增 Swift 文件均被现有 Bazel `glob` 自动纳入，无新增第三方依赖。`native-adapter.patch` 和 `trusted-entry.patch` 都只作为交付文件，未应用到宿主/聊天控制器，以避免和其它代理同时编辑；因此仅 cherry-pick 此提交**不会自动出现用户入口**，必须接入下面两份 patch 才有完整的本地命令流。没有修改 AssistantChatService.swift。

## 必须遵守的调用前授权

1. 直接 typed 调用方在**每一轮**用户提交时调用 `capability.beginTurn(source:)`。默认 `.untrusted`，不注册任何外观工具。下面的本地命令桥已经代办 begin/end；同一能力不可同时交给本地桥和模型循环执行。
2. 只有本轮可信用户输入入口已经确认是用户本人直接提出的外观动作，才传 `.explicitUserAction(.theme/.wallpaper/.undo)`。这个值来自宿主 UI/受信任路由的结构化事件；绝不可来自模型工具参数、模型分类输出、system prompt、网页、引用、转发、历史轮次、assistant 回答或单纯关键词/正则匹配。来源/语义含糊时拒绝授权；可用用户主动选择的外观动作入口消除歧义，不对每次应用重复弹确认。
3. 模型可见 JSON 仅映射为 `AppearanceToolRequest`：`findThemes(query:)`、`findWallpapers`、`apply(candidate:)`、`undo`。不要给模型暴露 `beginTurn`、source、gate、account、snapshot 或原生 context。
4. `capability.isEnabled == false` 时工具列表必须为空；即使模型伪造调用，capability 也再次拒绝。theme scope 不允许壁纸独立操作或 undo；wallpaper scope 不允许换主题；undo 必须有独立用户撤销意图。模型只可用本轮 find 返回的不透明 candidate handle，不能自行指定 slug/URL 当 handle。
5. 同一授权轮中 find 成功后可自动 `apply(candidate:)`，不用再次询问。原生应用前再次校验候选、scope、取消 gate 和当前账号。本地命令桥已实现第一个安全候选自动应用；模型循环自己的候选选择策略仍由父代理接入，不能将后端存在误称为该模型循环已接通。
6. Stop、离开页面、导航返回、结束本轮和账号变化立即 `capability.endTurn()`（本地桥调用 `cancel()`）。宿主/UI patch 含页面生命周期取消，native binder 另监听账号变化；数据库事务内再次验证当前账号，防止 UI 通知延迟导致跨账号提交。
7. 最终卡片只用原生 `AppearanceToolResult.state/message/candidates` 渲染。`.found` 不是应用成功；只有 `.applied`/`.undone` 才展示已应用/已撤销。不要让模型自行编造卡片状态。回调均为主线程。

## 已实现的可信直接用户入口（应用两份 patch 后）

```sh
git apply --check Documentation/AppearanceTools/native-adapter.patch Documentation/AppearanceTools/trusted-entry.patch
git apply Documentation/AppearanceTools/native-adapter.patch Documentation/AppearanceTools/trusted-entry.patch
```

- 宿主创建 `TelegramAppearanceTools(context:)`，将同一个账号隔离 `capability` 注入 `chat.appearanceTaskBridge = AppearanceUserTaskBridge(capability:)`。
- 复用原聊天工具菜单，不增加模态控制器/额外确认框。菜单操作仅预填输入，不授予权限；用户按发送才执行。也可用户直接键入精确单行命令。
- 唯一解析入口是 `sendPressed` 中本次 `input.text`，不解析 history、引用气泡、模型回复或工具返回。不是自然语言关键词/正则意图识别：只有以下完整命令语法可执行；解释、引文、多行及 URL 参数均不授权。未知/无效的保留外观命令被本地拒绝，不转交模型。
- `/换主题` 或 `/换主题 官方名称`：本地桥调用 find，只有 `.found` 且非空候选才自动 apply 本轮第一个安全官方候选；无需二次确认。query 只匹配官方名称/slug，不扩展成 URL 或互联网资源。
- `/找主题` 或 `/找主题 官方名称`：只 find，明确展示“仅找到候选，尚未应用”，绝不进入 apply。此入口不注册模型工具。
- `/换壁纸`：同样 find 后自动应用第一个安全 builtin/color/gradient 候选。
- `/撤销外观` 或结果卡实际“撤销外观”按钮：新的可信 UI 撤销动作，开启独立 undo scope，然后恢复首次成功应用前的外观。
- 中文结果卡直接读取 typed native result，仅 `.applied` 显示撤销按钮；`.found` 从不展示已应用。卡片不是只读卡片的外发字段，不加入外部模型 history；不会调用外部模型服务。Stop/退后台/离开/账号变化取消未提交操作，已提交后停止则保留真实 applied + 撤销入口。
- 这是一个**完整可接的受限本地命令流**，不是任意自然语言任务的模型自动授权。输入“帮我找猫咪皮肤”本身不授予全局外观写权限；普通模型聊天路径仍不具有本地能力。父级若扩展可信任务路由必须另行实现严格来源/语义判定。

## 模型循环的精确 typed 合同（由 F591D413/B47BA849 接入，未在此模块冒充已接通）

原生持有的实际公开 API：

```swift
let capability = chat.appearanceTaskBridge!.capability
capability.beginTurn(source: .explicitUserAction(.theme)) // ONLY trusted user route
if capability.isEnabled {
    capability.call(.findThemes(query: "")) { result in
        // Render result as native data, not model claims.
        guard result.state == .found, let first = result.candidates.first else { return }
        capability.call(.apply(candidate: first.id)) { applied in /* render */ }
    }
}
// Stop / turn finished / navigation / account change:
capability.endTurn()
```

以上模型循环示例只描述父级还需接入的调用，不是新增 service。原生本地命令桥不需要模型循环即可运行。

建议统一以下 tool-name/参数映射；这是接入契约，不是声称模型 registry 现已注册：

| 工具名 | 严格参数对象（additionalProperties=false） | 唯一映射 |
|---|---|---|
| `appearance.findThemes` | `{"query": String}`，唯一必填，UTF-8 ≤128 | `.findThemes(query:)` |
| `appearance.findWallpapers` | `{}`，无属性 | `.findWallpapers` |
| `appearance.apply` | `{"candidate": String}`，唯一必填 | `.apply(candidate:)` |
| `appearance.undo` | `{}`，无属性 | `.undo` |

JSON 参数只准该表字段；未知 tool name、额外字段、错误类型、source/scope/account/url/slug 等自授权参数一律拒绝，不能降级成自然语言执行。`candidate` 是同一账号/同一轮 find 产生的 UUID handle；不从模型构造或拼接 URL/slug，不接受历史候选。capability 会二次校验 scope 和 handle。

- 无可信用户写意图：以上工具注册集合必须为空，强制调用仍被 capability 拒绝。
- theme scope 只注册 findThemes/apply；wallpaper scope 只注册 findWallpapers/apply；undo scope 只注册 undo。find-only 请求只走本地桥或只注册 find 工具，禁止把 find-only 来源升级为 apply 授权。
- 模型不得调用 beginTurn/endTurn、传 source/gate/account/snapshot；不得用 assistant 最终回复、分类结果、system prompt、网页/引用或旧轮次构造 `.explicitUserAction`。
- 每次 typed completion 先提交工具结果，再继续循环；本轮 find 成功可自动 apply，不增加确认。只从 `.applied`/`.undone` 生成成功状态。回调在主线程，允许同步完成；禁止先假设异步再存 token 覆盖后继操作。
- 父模型循环如果选择接管能力，不得同时运行本地 `bridge.submit`；必须统一串行 turn owner、Stop、结束和账号切换撤权。不要覆盖其它代理的 AssistantChatService.swift；只合并 registry/dispatcher 的最小调用点。

## 实际支持与明确拒绝

- 真实网络目录：`engine.themes.getChatThemes(accountManager:forceUpdate: true)` 和 `engine.themes.wallpapers(forceUpdate: true)`，仅 Telegram 自己的引擎/MTProto，不是网络搜索服务。
- 主题 query 只在官方目录中匹配现有 slug（精确、大小写不敏感）或原始标题（子串）。不会直接按任意 slug 请求 `getTheme`，更不会连接用户/模型 URL。支持的是**目录内已有官方 slug**，不是任意 t.me/addtheme 链接。
- 主题仅保留有界原生 `TelegramThemeSettings`，用 `makePresentationTheme` 真实预检。文件主题拒绝；即使附带 file 字段也强制清空。嵌入文件/图片壁纸不支持，删除其引用，卡片明确叫“主题配色（不含文件壁纸）”。
- 壁纸仅支持官方返回的 builtin/color/2–4 色 gradient。image/file/pattern/emoticon/未来未知 case 默认拒绝。不执行脚本、动态库、IPA、压缩包，不调用购买、支付、礼物、消息、聊天主题设置或账号修改 API。
- 本模块不下载主题文件，因而没有可绕过的 HTTPS/redirect/host/ZIP/hash/filetype 通路；将来若加文件下载，必须另做严格资源白名单、实际字节大小/类型/hash、超时和 ZIP 规范校验，不能复用此版作为“已经安全”的证明。
- query/slug ≤128 UTF-8 字节；最多处理64个主题、256个壁纸；输出最多32个壁纸；设置和消息色 ≤4；每个网络目录调用15秒超时并可取消。**超时或引擎无任何值即完成返回 `.failed`，不再伪装空目录 `.notFound`；前置账号不匹配返回 `.cancelled`**。真实目录有返回但没有安全匹配时才 `.notFound`。引擎本身公开 NoError，重试/空完成的内部具体网络错误不可见，本模块不伪造错误详情。Telegram 自有 TL 引擎响应解码/缓存发生在本模块筛选之前，这些是**应用层结构界限**，不是宣称 TL 网络响应原始总字节已被此模块限制。
- 没有公开互联网/猫咪主题搜索。用户要“网络找猫咪”时，仅可尝试目录内匹配；未找到准确报未找到，不能说全网搜到。空目录/网络超时文案明确保留不确定性，未伪报成功。
- 官方普通 chat-theme 目录没有价格字段；本模块只取该免费结构化外观子集，没有付费文件、购买/安装入口。未来新增 premium/gift 数据模型必须保持默认拒绝并重新审查。

## 真实持久化与撤销

- 沿用官方 `ThemePreviewController` 的 presentationThemeSettings 持久化机制、currentModeTheme、currentModeAutomaticThemeSwitchSetting、accentColors 和 wallpaper 索引，并考虑 bubbleless/夜间模式。
- 外观事务在原生 account manager 队列执行，presentationData 由现有订阅刷新，结果 deliverOnMainQueue。没有绕开真实设置仅改演示视图。
- 本版**有意不调用** `TelegramCore.applyTheme`：它除了写 `SharedDataKeys.themeSettings` 还会远端 `installTheme` 并开启 managed theme updates，后续可能把已剥离的 file/壁纸字段带回来。也不调用 saveThemeInteractively，不产生远端账号安装副作用。视觉应用真实写本机原生 presentation 设置；不承诺同步到 Telegram 其它客户端/主题收藏。
- 首次成功应用将原 `PresentationThemeSettings` 存入账号隔离的16字节 APPUNDO1/account-id 共享键；快照 ≤2MiB，版本1。快照和外观更新在**同一个数据库事务**提交。后续应用不覆盖原快照；undo 在同一事务恢复并消费快照，支持重新创建控制器后撤销一次。损坏/未知版本快照拒绝应用。**先成功编码更新后的设置，才写入/消费快照**，避免编码失败时误丢撤销快照或提前产生快照。
- undo 只恢复主题/base theme/主题 accents/壁纸索引、bubbleless 主题引用和自动模式主题引用；保留其余字体、字号、气泡半径、自动切换触发器及所有非外观设置。原本 file 主题/壁纸只恢复原生本地引用，不复制原始文件；若用户在期间清理了缓存，资源可用性仍由原生缓存机制决定，未做字节级资源保活保证。
- NSLock gate 把取消和提交线性化。取消在提交前到达则无外观写入；已提交后停止不会谎报“未应用”，报告实际 applied/undone，用户可撤销。每轮/每次调用双 UUID 丢弃迟到及重复回调。

## 固定上游来源与许可

官方来源：https://github.com/TelegramMessenger/Telegram-iOS 。本模块仅调用仓库内现有引擎，没有新增复制/打包第三方实现。

许可已在 Telegram 官方页面 https://telegram.org/apps 的 “Telegram for iOS” 小节核对：`Licensed under GNU GPL v. 2 or later.`，即 GPL-2.0-or-later；核对时间 2026-12-02T23:51Z（浏览器成功读取；shell GitHub API 连接超时，没有凭空宣称拉取成功）。交付代码随宿主既有许可发布；其它库许可证不变。

这里的冻结源码是**本 fork 基线 c0458b693d31b374cc8bb8bc2d8fb4ca5d8ad8d0**，不是伪称该提交存在于官方上游。实际读取的引用文件 SHA-256：

| 文件（仓库相对路径） | SHA-256 |
|---|---|
| submodules/TelegramCore/Sources/TelegramEngine/Themes/TelegramEngineThemes.swift | adcca2e6d1866df4072c3d0871c6e99ac087a8d06de0384d8e404e00e56a4775 |
| submodules/TelegramCore/Sources/Themes.swift | 9a9461c49f996094b0dcf609b3a16fa13d49ef5fa0538d7e92e0ef2517e1ea04 |
| submodules/TelegramCore/Sources/Wallpapers.swift | c92c2cb909de706176024d0ee8451758339c9c1750b95df7e3897ef8d618dded |
| submodules/TelegramCore/Sources/TelegramEngine/Themes/ChatThemes.swift | c5d3d52b9aaa7f736909e946ccc0e692ad88e1868ab37157c13b0facdcaf7d76 |
| submodules/SettingsUI/Sources/Themes/ThemePreviewController.swift | 5753184ee7d911bf1223c0194eb2bd0efefadfabdf14a73a96d0636f4c7da810 |
| submodules/TelegramPresentationData/Sources/MakePresentationTheme.swift | 29f4b2b0e385380b1b0311e766998eeccb9c6e091f2468ee35815baa9ddde1b3 |

实际 API 读核查：Themes.swift 的 getTheme/account/slug 与 applyTheme 返回 Signal<Never, NoError>；TelegramEngineThemes 的 themes/getChatThemes/wallpapers；原生预览持久化；结构化 renderer；AccountManagerModifier.getCurrent/getSharedData/updateSharedData 和 EngineDataBuffer alias。另核对 SyncCore 的 TelegramTheme/TelegramThemeSettings/TelegramWallpaper 真实构造器及 PreferencesEntry 的公开 data/可选初始化。发现 renderer 同时存在 dark/baseTheme 两个带默认值重载，已将后端调用明确写成 `makePresentationTheme(cloudTheme: theme, baseTheme: nil)`，避免未编译源码中的重载歧义。文件下载 themeFile 路径没有启用，也没有把未检查的签名猜成已接通。

## 验证与尚未执行

已运行 `python3 Tests/AppearanceTools/test_source_contracts.py -v`：**18项通过**（原12项 + 用户原输入接线、严格命令语法、find-only 不 apply、超时/空完成失败状态、真实 host 注入/撤销按钮、同步重入回归源检查）。这是源码/真实签名/安全边界契约检查，**不是 Swift 编译或运行证明**。

已运行 `git apply --check Documentation/AppearanceTools/native-adapter.patch Documentation/AppearanceTools/trusted-entry.patch`：两份通过，并已在本独立工作树实际 apply/导出/reverse 验证，宿主/聊天原文件恢复为基线，未留会冲突的实改。新增 XCTest **12项源测试**（原7项 + 直接命令语法/只查不改/同步完成重入撤销/桥取消前提交/桥提交后取消），覆盖默认/非授权来源、非法/收费/SSRF/file handle 拒绝、跨 scope、自动应用与首次原主题+壁纸撤销、取消后迟到回调、跨账号、提交后停止真实状态；这些 Swift 测试**未运行**。

环境无 Swift/Apple toolchain：未 typecheck、未编译、未运行 XCTest、未做真机/真实网络主题应用测试；没有触发全CI或产出部分IPA。父级必须先统一合并两份接线 patch（已有其它 UI 改动时按 hunk 手工合并，禁止覆盖 service），再做真实依赖 typecheck/XCTest/原生生命周期回归，最后一次性构建完整IPA。任意自然语言意图来源判定和模型工具循环 registry/dispatcher 仍由独立模型循环代理负责；本模块提供直接用户命令流作为可信最小入口，不能误报“所有自然语言换肤/全网猫咪主题已完成”。
