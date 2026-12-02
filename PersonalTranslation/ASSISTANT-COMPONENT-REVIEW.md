# OA 助手 / 独立 AI 翻译组件交付审查（2026-12-02）

## 精确范围与最新产品决定

起点：`repair/build19-import-native-20261202` 的 `3c1970595ccc8ba97559409c012f68b3a4d37cf2`，其父 `1b7337e9fea154bdcb0bf7c1978e8aa70a6d1991`。固定审计祖先仍是 `19804a6dc2881c17fde01144703fa2a5c2a096b3`。

用户中途最新指令“两个翻译都启用”覆盖上一轮“移除全部外部翻译入口”：**Telegram 官方翻译保留原默认路径、Premium/地区/服务端限制；另列显式 `AI 翻译` 动作**。不是恢复旧 SIWC 登录页，不是官方失败自动切 OA/API，不双重发送。供应商/模型只复用一套 registry 和设备钥匙串。授权管理只有助手内的“授权”入口，翻译 sheet 不再复制配置表单。

## 本次实际新增代码，不等于设备验证通过

- `AssistantChatCore.swift`：独立聊天 turn/context/request builder，非翻译 prompt；Codex 固定官方 `/responses`，兼容 Responses / Chat Completions 均请求 SSE，`store=false`，无外部工具定义。最多16条请求 turn、单条用户8 KiB、上下文总32 KiB，不静默截断；越界要用户清空。已完成输出上限192 KiB；过长输出导致下一轮上下文超限时明确拒绝。明显粘贴凭据/验证码模式本机拒绝；此启发式不能证明任意手写文本不含秘密。
- `AssistantStreaming.swift`：URLSessionDataDelegate 真正分块接收，不调用返回完整 Data 的旧翻译 transport。独立 ephemeral/no-cookie/no-cache/拒绝重定向；HTTP/MIME/声明长度前检、累计1 MiB、事件/单行256 KiB、2万事件、输出192 KiB、272项且单项最多4 KiB的队列；溢出失败而非丢块后假成功。UTF-8跨字节分片、LF/CRLF/CR，完成性验证；Chat Completions 必须 `stop` + `[DONE]`，Responses 必须 completed 且最终文本和增量一致。EOF/取消/failed/incomplete/tool-call finish 不能变成成功。
- `AssistantChatService.swift`：独立聊天 actor、同一时刻一个聊天请求、50 ms界面更新节流、完整结果才返回成功。无refresh/401重放/收费fallback；错误只有固定本地中文分类。模型输出是文字，不能调度工具、改变权限或触发外观。
- `AssistantChatController.swift`：UIKit UITableView 气泡、输入框、停止、provider/model picker、单次同意、原文只读卡片、复制和清空。本窗口对话只驻内存，最多64个可见气泡，离开/后台取消；失败与取消的部分回复不进入后续上下文。切换供应商/模型清空窗口上下文，防止跨服务误发。这里是最小原生UIKit聊天，不是Telegram云端会话，不造Peer，不向Postbox写消息；**没有声称复用完整 Telegram ChatController/ListView/消息气泡组件**。
- `AIAssistantNativeController.swift`：小飞机入口真正 push 到 Telegram `Display.ViewController` 导航栈，而不再直接打开全屏授权 Form。复用官方 presentationData/navigationBar/theme颜色并跟随更新；未修改全局主题engine。嵌入上述UIKit子控制器，未引入TG发消息能力。账号只读投影为 `account_selected`、`premium`，不传peer/name/phone/id。
- `AssistantTranslationController.swift`：独立轻量 UIKit pageSheet，目标语言固定列表、原文/结果、服务/域名/model/字节数、单次明确外发同意和停止。调用原有独立 `CodexImportedClient.translate` 翻译prompt，不调用聊天API、不写聊天history；翻译仍是原有有界完整结果实现，**未声称翻译已改成增量SSE**。使用同一provider/model/Keychain与原有安全有界transport，不恢复第二套API配置。sheet不是官方TranslateUI组件，完整官方样式复用后续再做。
- 消息菜单 `AI 翻译` 与原 `翻译` 并列且独立。secret/protected/ephemeral/expired/action media、Telegram通知/验证码服务来源、转发服务来源和明显OTP文本在进入外部路径前阻断；sheet与provider调用再次验证。原官方翻译动作及5个RPC、整聊订阅、设置搜索未修改。

## 三个工具的实际能力 / 外发范围

只读工具是**用户点选的本地枚举工具**，不是开放给模型自主调用的function-calling agent。本轮没有伪装实现模型工具循环。

- `get_account_summary`：当前账号上下文是否存在、Premium布尔/unknown；无身份、手机号、username、session。
- `get_app_info`：仅校验过的数字点号version/build和系统major；不返回deviceID、bundle凭据、路径或环境变量。
- `get_safe_diagnostics`：从现有受控内存ring快照计数固定HTTP状态行，不返回原始快照/启动报告/自由日志。返回范围明确包括保留错误摘要可能重复的行，**不是精确请求计数**，不冒称覆盖所有HTTP或crash。

卡片默认仅本机显示。点卡片后展示确切字段和值、接收域名/model及收费提示，必须“仅本次发送”；只送该卡片，不带其他会话，对其回复也不加入后续聊天history。普通聊天的同意说明本窗口turn/字节范围，不发送卡片、TG历史或TG身份。模型不能发TG消息、删消息、登录、修改安全、转账、读取任意文件/原始日志/钥匙串或执行代码。认证token/account header仅按既有协议发给用户已选模型服务的认证层，不进入模型输入/卡片/日志；TG authkey/session/OTP/2FA/APIhash/privatekeys没有读取接口。

## 外观工具分期，未实现

只有跟随用户现有Telegram主题的界面配色。**未实现**联网查找/下载/校验/应用免费TG主题或壁纸，也没有假成功tool result。后续按最新授权：只有用户明确提出换肤任务才能启动；免费兼容、HTTPS受信来源、hash/type/size验证、不执行JS/代码/IPA、不自动购买；保存原主题并提供撤销；模型内容不得提升权限或自发换肤。不要沿用旧“每次预览确认应用”产品要求。

## 开源与协议复核

沿用 `OPEN_SOURCE_REUSE_AUDIT.md` 的固定来源/许可：官方TG `24638bc69bd083981b178dd1e7f921eebbf7fc46`（GPLv2-or-later），Swiftgram `b460f1d8948e725331b34981cc2a563aeeae97fd`、Nicegram `685332a0180955f6badf086cc4a3caf8974803bd` 的新增模块授权未确认，不复制；Kelivo `f622e5fe8d204a35d83d5d1d71bd09d8c6d19430`（AGPL-3.0）仅协议参考。实际复用本仓TG导航/主题和已有registry/Keychain/导入/诊断，不整仓迁移。

本轮再读取官方 Codex `51957a2da59d330260046b92d5bed01b5a42d7b1`（Apache-2.0）的 `codex-rs/codex-api/src/endpoint/responses.rs` 与 `src/sse/responses.rs`，核对SSE Accept、delta/completed/failed/incomplete及无completed不可成功的契约；没有复制Rust或加入SDK。协议参考不是保证所有供应商/模型可用。

## 验证分层（不得合并成“聊天已测试通过”）

1. Linux已运行：新增8项源/变异门禁（含10种危险删改拒绝），既有导入8、诊断6、模型5、本聊天4、批删集成8及其UI/参数保护、翻译集成、设置/钱包、启动/传输源门禁；精确结果见交付消息。不访问真实授权ZIP、不输出任何secret、不调用真实OAuth/模型、不删消息/转账。
2. 新增 `AssistantChatTests.swift` 10个合成XCTest：所有UTF-8分割点/CRLF/CR、完整性/长度/工具finish/截断/最终不一致、大小界限、请求隔离、context/凭据、只读投影、生产consumer、401、取消、敏感翻译零transport。**本机无swift/Xcode，尚未执行**。尝试安装第三方Swift语法解析工具未成功，不能把它当作编译通过。
3. `ci/assistant-component-preflight.sh` 是可独立运行的macOS无Secrets组件预检：两个包XCTest、ManualAITranslation iOS Simulator build、集成源码Apple Swift parse。**parse不是SettingsUI/TelegramUI类型检查**；这两个集成处仍需其真实Bazel图的编译或后续完整构建。
4. 未运行：组件macOS CI、真机界面/键盘/后台流取消/主题变化、真实供应商资格/401结果、完整Telegram编译/IPA。不要启动3小时全包来代替先做组件预检。

## 单独 Actions 测试建议（只方案，未注册或启动）

在现有受审master workflow之外另设 `workflow_dispatch` 组件workflow，`permissions: contents: read`，macOS runner，30分钟上限，`checkout persist-credentials:false, submodules:false`；以已审feature完整40位SHA作为唯一checkout ref，验证checkout SHA后执行 `bash ci/assistant-component-preflight.sh`。不引入/读取/覆盖已有Secrets，不建Bazel、不archive、不上传IPA/源码日志包、不付费模型请求。只在组件通过后，由父agent审阅native集成类型检查，再决定整包。原GitHub jobs1/Swift1/JVM2GiB、Codemagic profile、Metal真AIR/只读mount、ZipInfo/MachO、固定祖先与61条既有审计路径均保留；哈希仅更新本轮确实审阅修改并追加新文件。
