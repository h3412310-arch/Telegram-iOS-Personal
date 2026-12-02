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

## 2026-12-03 冻结验收矩阵（覆盖上文旧交付/分期表述）

**交付规则：当前稳定性补丁仅本地提交，不推送、不启动组件或整包 workflow、不发布单项 IPA。所有已确认需求统一整合、逐项验收后只交付一个最终包。源码/测试存在不等于编译、设备、服务验收通过。**

录屏 `video_003D4DFA.mp4` 的关键帧证明：初始确有 AI 助手页、供应商/授权/工具/发送；打开工具后背景变小飞机，再变设置首页，popover 仍在。不能再把“聊天从未挂载”定为事实，也不能称 App 整体卡死（背景导航仍可操作）。`Display/Source/ViewController.swift` 的 UIKit `present` 重定向 window root，`dismiss(animated:)` 在 TG 导航中是 `filterController`；旧助手直接 UIKit present 且无 owner 清理，构成与录屏吻合的确定危险路径。哪一次 UIKit 内部回调实际进入哪级 presenter，仍需设备观测，未做堆栈采样，不宣称已证明死锁。build20 的 No events 是未埋点，不是无卡顿证明；启动 phase 12 terminating 不是 crash 证明。

本地补丁：UIKit 子 VC 挂载移至原生 `viewDidLoad`，显式桥接 TG 手动 appearance 与 UIKit child，遵守 ignoreAppearanceMethodInvocations；覆盖 UIKit dismiss 仅关闭本 owner overlay，TG 原生无参数 dismiss/back 不变。presentation 要求真正显示、同 window、TG 栈顶、单实例；当前上下文、iPad 正确 anchor/禁止背景穿透；菜单关闭/取消/后台/导航离开清理及迟到任务 generation 作废。`viewWillLeaveNavigation` 结束输入；交互返回取消后允许重新打开菜单，不恢复已取消请求。底部仅由 UIKit keyboardLayoutGuide 处理，不重复扣 intrinsic bottom；浅色输入框有边界。新增受控事件和 off-main 可取消工具投影，快照只拷贝 ring 时持锁，格式化与 Bundle 读取在锁外。所有这些**仍待 Apple 类型检查及设备验证**。

状态：`源码已有`=只说明实现存在；`本轮修补待验`=本轮修改但无设备结论；`未完成`=最终交付 blocker；`真实联调待验`=不能用合成测试承诺服务授权成功。

| 冻结项 | 当前事实 / 状态 | 最终验收门槛 |
|---|---|---|
| TG 聊天列表固定置顶本机 AI 会话 | **源码已有，Apple 类型检查/真机未验**；原生 ListViewItem/Node、固定本机独立行已接真实助手 factory/navigation，不是完整 peer-backed ChatListItem/ChatController | namespace `local.ai-assistant.v1` + AccountRecordId，按账号隔离；全部聊天及普通 root 文件夹顶部加载片中位于 Header 下/Archive 与云置顶前；不伪造 peer、不写云端 pinned order、不占 pin 槽或重排真实行、不将正文写 TG/收藏。Archive/forum/Saved/side/inline/preview/picker 不显示。**搜索独立索引未实现（含命中名称），明确使用全列表可发现入口的最低回退，不声称搜索支持**；重启重建入口、历史仅实例内存、编辑禁点、切账号/空列表/只 Archive/真实置顶排序仍需设备验收 |
| 原生导航、聊天挂载、输入键盘与菜单 owner | **本轮修补待验**；UIKit child + TG 容器，不是完整官方 ChatController | iPhone/iPad 横竖屏/分屏，键盘开关/交互收起，菜单选中/关闭/点外部/快速重入、返回/交互 pop 取消、后台回来均无跨页残留，无导航误 pop；不得以空白占位替代聊天 |
| 中文工具与有效本机卡片 | 中文账号安全摘要/应用与系统信息/本机安全诊断摘要已有；新增来源、权限边界、外发策略字段；仍属窄投影 | 三工具都能运行/取消/完成，卡片内联；无身份/手机号/ID/session/凭据/正文；普通聊天默认不含卡片，外发只含本次明确同意字段；更丰富有效诊断仍待完善，不把 HTTP 行计数冒称完整日志 |
| Minis 稳定流式呈现与自然原生工具菜单 | **窄 coalescer 源码改编已合入；完整 coordinator/原生工具菜单未完成**；真实 SSE consumer 已接 length/newline gate 和 final flush | stable block/toolID、final flush、取消和渲染状态分离；TG 原生 ActionSheet/ContextController owner context 优先，减少突兀模态；弱网/大流/停止/离开/回入无旧输出污染 |
| OA / Codex / Kelivo 导入与协议矩阵 | 描述符 ZIP 兼容/有界读取已有；并非所有厂商 OAuth 通用 | 分别验证两份用户归档描述符，apiKeyBearer + Chat Completions/Responses、Codex oauthBearer、oauthRefreshGrant 支持范围；未知协议/路由 fail closed；不读/打印真实秘密，不擅自刷新或收费重放 |
| expiry / 401 可行动诊断 | **鉴权补丁已合入，源回归已过**；过期与远端401分别分类，真实有效授权联调未验 | 过期与远端401分开，清晰导向重新授权/更换有效凭据/协议检查；401不证明服务资格；**真实有效授权联调待验**，不得承诺修 UI 后401自然消失 |
| 真正聊天 SSE 与停止 | 源码已有有界增量 transport/终态校验/停止；Swift合成及设备尚待统一执行 | UTF-8分片、Chat Completion stop+DONE、Responses completed/final一致；EOF/failed/tool finish 不成功；停止/切页/后台取消transport及迟到render，无自动重试/切换付费 |
| 双翻译官方 + 独立 AI | 源码已有并列入口、同一registry；独立AI翻译仍是有界完整结果，非增量SSE | 官方权限/地区/订阅/RPC不变；AI明确外发scope，不fallback或双发；secret/protected/ephemeral/验证码/服务敏感来源先本机拒绝；原生自然结果UI和停止实测 |
| 模型受限只读工具循环 | **源码已合入，待统一 Apple/设备/服务验收**；仅明确授权的 Responses/Codex 路径开放固定快照 function_call 循环；普通文字仍 tools=[]；**CC 工具 wire 尚未实现，带 grant 在凭据/网络前拒绝** | typed 三工具 strict 空参 schema、整批预检、3工具轮/8调用/64 KiB/180秒、不可变已批准快照；无 completed/参数不一致/未知工具/重复 ID/超限/取消均不续传；模型绝无发删TG消息、钱包、登录、安全修改、任意文件/shell权限；本次外发明确同意，不因模型内容扩大权限 |
| 明确换肤任务后的安全免费主题/壁纸获取、应用、撤销 | **未完成，agent E54114F9 在独立 worktree 开发，尚未收齐/合入**；当前主树只跟随现有主题颜色 | 仅用户明确换肤任务启动联网，免费/HTTPS可信源/兼容格式/大小hash约束、不执行脚本；复用TG主题engine，保存旧状态、一次操作可撤销，取消/失败恢复；不自动购买、不新增第三方权限 |
| 批删 UI 去扫描遮挡与成功窗，保留一次原生确认 | **inline 扫描/完成及取消补丁已合入，源回归已过**；真机交互未验，本轮未真实删除 | 不遮挡扫描、不弹多次成功窗，一次原生明确确认；当前会话/作者/可撤回范围/限流/取消/未知在途保守处理原安全门禁完整保留；不得真实删除作冒烟 |
| 猫咪上传/下载开关与统一日志 | 原 scoped transfer 与设置入口保留、源回归通过；新跨模块统一观测**未完成** | 开关有效且只影响受审路径，原推送/加密/CDN/Rust隔离不变；读工具、授权、导入、翻译、外观、加速固定事件关联；不把本轮助手事件冒称已覆盖全部模块 |
| 诊断与发布完整性 | 本轮助手固定事件已加：open/view_ready/menu_open/menu_dismiss/readonly_tool_start/finish/cancel/error，加拒绝呈现事件；内存有界 | 固定枚举字段，无secret/身份/正文/任意error文本；人工导出范围清楚，非crash收集器；100精确摘要（保留96原路径，追加4）及固定祖先已离线核验，资源/Metal/ZIP保护未改动、未运行生产构建；合并后一次整合组件/生产测试+设备矩阵后才发唯一包 |

### Minis 来源与许可冻结

官方完整源码：`https://github.com/OpenMinis/OpenMinis`，固定 `1a71df0f381cefde80bf912b723de6f9831bc177`，GPLv3（父代理已核实；独立审查位于 `/var/minis/workspace/minis-source-review/`）。参考点：`ChatModels` 稳定 block/tool ID，`MessageListV3Coordinator` 与 `Streaming.swift` 的合并刷新/final flush，`AIChatViewModel` Lifecycle/Cancel 的离开 latch 及 render/task 分离。**本轮没有复制其源码**。后续若复制/改编要保留版权/许可/来源及修改说明并履行对应源码义务。TG 容器优先；Minis iOS26.2/Swift6 不能整套引进 TG iOS15，不导入 iSH/Agent/shell 框架，不增加工具权限。

### 合并与统一验证顺序（不是批准单项构建）

1. 先合本轮稳定性提交：原生容器、聊天菜单/取消、诊断及测试、精确摘要。当前基于本地 `36dee6a618`，其 source tree 与已发布 build20 的审阅 tree 对齐；远端含独立 CI 祖先修复，不 reset/覆盖远端。
2. 父代理再合 `flow-codex` 的批删 UI/401。若同时编辑 `Diagnostics.swift`、诊断/聊天测试、reviewed hash gate，逐段保留两侧语义，最后统一计算摘要；不得以 ours/theirs 覆掉另一补丁。
3. 独立完成本地置顶 row、原生工具菜单/稳定呈现、受限工具循环、主题应用撤销等未完成 blocker，再审协议支持矩阵；保留本轮安全边界。
4. 所有功能收齐后一次执行整合 macOS package XCTest、iOS组件build、SettingsUI/TelegramUI/ChatList真实依赖图类型检查；parse 不替代类型检查。真实授权联调只在明确有效授权范围内，不通过付费探测或删除/钱包动作验证。
5. 统一设备验收、生产构建/Metal/ZIP检查；出错回源码修复，最终只交付一个整合 IPA。原 workflow 的旧 SHA/tree 必须在父代理合并完后改成**准确最终commit/tree**，不能从旧 `70ccf1d...` 启动；不让CI dirty checkout覆盖工作树。

## 历史组件 Actions 建议（已被上面统一交付规则约束；本轮不注册/启动）

在现有受审master workflow之外另设 `workflow_dispatch` 组件workflow，`permissions: contents: read`，macOS runner，30分钟上限，`checkout persist-credentials:false, submodules:false`；以已审feature完整40位SHA作为唯一checkout ref，验证checkout SHA后执行 `bash ci/assistant-component-preflight.sh`。不引入/读取/覆盖已有Secrets，不建Bazel、不archive、不上传IPA/源码日志包、不付费模型请求。只在组件通过后，由父agent审阅native集成类型检查，再决定整包。原GitHub jobs1/Swift1/JVM2GiB、Codemagic profile、Metal真AIR/只读mount、ZipInfo/MachO、固定祖先与61条既有审计路径均保留；哈希仅更新本轮确实审阅修改并追加新文件。

## 2026-12-03 三补丁整合后的范围更正

上文“本轮没有复制 Minis 源码”仅描述当时版本。本次在生命周期 `62224bef` 之后合入 `bb2a001c`（鉴权/删除 inline UI）和 `3f3c0bc7`（固定 OpenMinis GPLv3 源码的窄 coalescer 改编）。真实生产 `AssistantChatService.consume` 的 parser.feed → coalescer.offer → update 与 parser.finish/取消检查 → coalescer.finish → final update 已接线，同时保留 typed auth safeFailure、single-flight、原生弹层所有者及导航/后台取消，不是死代码或整页替换。

固定来源、修改通知、原文和完整 GPLv3 已保留，详见 `MINIS-SOURCE-REUSE.md`；全依赖/分发/安装义务未法律放行。旧外部 Swift 七项合成结果的 service hash 属于改编独立提交，不能冒称整合后执行。合并后仅执行本机 Python 静态/变异回归及离线组装合成壳，无 Apple SDK；macOS 包 XCTest、Simulator 编译、TG 类型检查、设备弹层/导航/SSE 仍待统一验收。组件 preflight 增加鉴权、两侧语义、删除 policy/界面及 Transfer 回归，未触发执行。

置顶工具、模型只读工具循环、自动免费主题并未在本次整合新增或宣称完成；仍待独立补丁全部收齐后按用户要求一次完整交付。未推送、未启动 CI/整包、未生成部分 IPA。

## 2026-12-03 原生置顶本机助手整合更正

原生 row 提交 `27b0a59328d17fa75b397b22d99a94b6596aa61d` 已一次 cherry-pick 到三补丁完整分支；无内容冲突，现有 `AIAssistantNativeController` 未改写，生命周期/鉴权/删除/Minis consumer 语义均保留。全列表及普通 root 文件夹为独立本地固定行，不是云 peer、机器人或云 pin。搜索独立索引本补丁明确不支持（含匹配名称），使用已声明的全列表可发现回退；不是承诺已有搜索后静默遗漏。完整行为、官方原文固定来源和 GPLv2-or-later 复用说明见 `Tests/LocalAssistantList/README.md`。

跨模块链为 ChatListUI → AccountContext 公共协议 requirement → TelegramUI `SharedAccountContextImpl` → SettingsUI 公共 factory → 内部现有 controller。AccountContext 的 public extension 提供同签名 nil 默认实现，覆盖非 app conformer，不要求预览/测试壳补入口；生产实现显式覆盖，ChatListUI/AccountContext 不反向依赖 SettingsUI。各新 Swift 文件由既有 BUILD source glob 收入。新增九项 XCTest 属于 Bazel `//submodules/ChatListUI:ChatListUITests`，依赖真实 ChatListUI/Display/Postbox/TelegramCore/TelegramPresentationData；两个独立 Swift package 不包含它，也不能验证 TelegramUI→SettingsUI 的生产桥接。组件 preflight 纳入本机行 Python 源回归和原生源语法 parse；**parse 不是 typecheck，不执行九项 XCTest**。真实四模块依赖图类型检查、ChatListUITests、Simulator/设备仍为最终统一验收门槛。

精确摘要保留三补丁版本原 85 路径，追加本机 row/bridge/factory/现有调用点/tests/docs 11 路径，并仅更新确已修改的文档、preflight 和源测试摘要；固定审计祖先 `19804a6dc2881c17fde01144703fa2a5c2a096b3` 及资源、Metal、ZIP、签名保护不变。本机为 Linux，无 Apple SDK；未请求外部 Swift 编译服务，未访问真实 OA、未删除、未操作钱包/费用/权限。模型工具循环和自动主题由独立 worktree 继续开发，此轮未实现或冒称完成；仍不推送、不启动 CI、不发部分 IPA。

## 2026-12-03 受限只读循环统一合入更正（当前状态，以本节及冻结矩阵为准）

在主树 `79b7b6bd8c726473d9039f17eb38146ae8f9a71c`（tree `f5c97cef60031a4f4f728b8dbc9b9d48bb04f93f`）上仅一次 cherry-pick `118bce1c6bd3d6be78a126886ef1310208063490`，得到 `97c358f6c95`。无内容冲突；首次提交因本机缺 committer identity 停在已暂存事务，核对 CHERRY_PICK_HEAD 后以既有 Minis Repair 身份 continue，并非重复 cherry-pick。未覆盖任何置顶文件或稳定 owner 容器；stable block/tool ID、generation、Minis 普通/工具终轮 validated final flush、typed auth、single-flight 与后台/离开取消均保留。

Responses/Codex 的真正 function_call 循环已经有源码实现，只接收本次明确批准并逐字段展示的不可变本地卡片快照；三工具严格空参、全批预检、3工具轮/8调用/64 KiB/180秒、完整 SSE 终态核验。普通文字请求依然 tools=[]；Chat Completions 工具 wire **尚未实现**，grant 在凭据访问/网络前拒绝，普通 CC 的 tool_calls/function_call 也拒绝。旧空 tools 断言完整保留，新增精确断言保护授权分流而非删除安全测试。详细协议和八项未执行 XCTest 见 `READONLY-TOOLS-IMPLEMENTATION.md`。没有任意设备读取/文件/shell、账号身份/秘密、TG发删、钱包/费用或写工具扩权。

本机完整源回归：15个 test_*.py 文件通过，其中10个 unittest 文件共78项（助手11、只读8、整合4、auth7、诊断6、models5、当前会话4、批删集成8、nativeChatList17、provider8），另5个断言脚本覆盖双翻译/钱包、UI合同、启动、Transfer、设置。`run_tests.py` 额外重跑批删8项通过后，因无 swift 无法启动其 SwiftPM 部分；**该完整 runner 未通过，不计为 Swift 测试成功**。启动/Transfer/设置的 Swift 执行亦明确 SKIP。Minis `--assemble-only` 成功，包含新只读类型/依赖 stub，仅离线组装；未调用 --remote/CE，旧 validation.json 仅历史证据。新增八项只读 XCTest、旧 package XCTest、ChatListUITests九项、Apple parse/typecheck/Simulator/设备、真实服务仍全部未执行。

原96个精确 pin 无删除，追加4个只读源码/测试/文档路径至100；实际改动摘要重算，固定祖先 `19804a6dc2881c17fde01144703fa2a5c2a096b3` 与 CI 资源、Metal、ZIP、签名保护保持。新增 Swift/module/test 由既有 Bazel glob/SwiftPM 自动发现，无新 SDK/framework；仍须统一 Apple 检查 Swift5.9 actor/task-group sendability、180秒 watchdog 与 URLSession 取消，以及 TG 四模块真实类型图。既有 OpenMinis GPLv3 材料与分发法律门槛不变。

**主题模块 agent E54114F9 尚未收齐/合入，当前不是最终功能验收完成。** 保持主 integration 本地干净提交，不推送、不触发组件/整包、不发部分 IPA。下一阶段先收齐主题并按 diff 审查，再统一批准无 Secrets 的 Apple 组件/真实依赖图测试、设备矩阵，最后才考虑唯一完整包；CC 工具 wire 仍为明确待决范围，不擅自新增实现。
