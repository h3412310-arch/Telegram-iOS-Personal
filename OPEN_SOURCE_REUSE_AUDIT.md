# 开源优先复用审查（2026-12-01）

## 范围、来源身份与结论

审查起点为本地 `bc203f3f3a9150a93411ed1e4506a3a5ad27af6d`，分支 `codemagic-device-unsigned-20261130`。先盘点已有实现，再有限核对真实仓库的完整 GitHub tree、README、相关原文与许可证；没有整仓引入、替换网络栈、删除既有安全门槛或使用用户凭据。以下“未找到”仅限列明的文件/检索范围，不表示第三方没有任何同类功能。

|标记|真实仓库、固定提交与许可证据|
|---|---|
|T|[TelegramMessenger/Telegram-iOS@24638bc69bd083981b178dd1e7f921eebbf7fc46](https://github.com/TelegramMessenger/Telegram-iOS/tree/24638bc69bd083981b178dd1e7f921eebbf7fc46)。[Telegram 官方 apps 页](https://telegram.org/apps#source-code)直接指向该仓库并声明 iOS 为 **GNU GPL v2 or later**。固定 tree 根没有 LICENSE，GitHub license 为 null；不能将“无根许可证文件”说成“无许可证”。保留既有各组件版权/许可证，发行还需完整源代码与依赖告知审查。|
|S|[swiftgram/Telegram-iOS@b460f1d8948e725331b34981cc2a563aeeae97fd](https://github.com/swiftgram/Telegram-iOS/tree/b460f1d8948e725331b34981cc2a563aeeae97fd)。实际是 Telegram fork；README 标明 Swiftgram、App Store 与官方频道，tree 有真实 Swiftgram 模块。GitHub license=null，根无 LICENSE，未核实第三方新增模块的独立授权，**不复制其实现**。继承的 Telegram 代码不能证明其全部新增代码授权。|
|N|[Nicegram/Nicegram-iOS@685332a0180955f6badf086cc4a3caf8974803bd](https://github.com/Nicegram/Nicegram-iOS/tree/685332a0180955f6badf086cc4a3caf8974803bd)。GitHub 元数据为实际 Telegram fork，描述为独立 Nicegram iOS 客户端、homepage 指向 nicegram.me/download，tree 有 Nicegram/NGTranslate、NGLogging 等实现；不是凭仓库名称判断。GitHub license=null，根无 LICENSE，独立新增模块授权未确认，**不复制**。本次 nicegram.me 根站请求 403，未宣称完成额外官网反向身份认证。|
|K|[Chevey339/kelivo@f622e5fe8d204a35d83d5d1d71bd09d8c6d19430](https://github.com/Chevey339/kelivo/tree/f622e5fe8d204a35d83d5d1d71bd09d8c6d19430)。实际 Flutter LLM 客户端，核对根 [LICENSE](https://github.com/Chevey339/kelivo/blob/f622e5fe8d204a35d83d5d1d71bd09d8c6d19430/LICENSE)：**AGPL-3.0**；仅核对数据/协议契约，未复制 Dart、SDK 或凭据服务。|
|C|[openai/codex@51957a2da59d330260046b92d5bed01b5a42d7b1](https://github.com/openai/codex/tree/51957a2da59d330260046b92d5bed01b5a42d7b1)。OpenAI 组织官方 CLI，核对根 [LICENSE](https://github.com/openai/codex/blob/51957a2da59d330260046b92d5bed01b5a42d7b1/LICENSE)：**Apache-2.0**。本次默认分支已前进到 9a8b299471fb645d2c2b6d6191d465bdfe4642e3，仍使用已核验的上述契约提交，不冒称持续兼容 HEAD。|

下表的标记均对应上述固定 commit 和 license 结论；路径均可在固定 tree 逐级打开。更细的导入协议约束去重保留在 `PersonalTranslation/IMPORT-PROTOCOL-REVIEW.md`。

## 按功能逐项决策

### 1. 原生删除旁“本聊天本人批删”

- **实际复用 T**：既有 Telegram `Api.functions.messages.search`、`.inputPeerSelf`、消息解码与 namespace、`messages.deleteMessages` / `channels.deleteMessages`，SwiftSignalKit 生命周期、原生 ContextMenu/ActionSheet。对照 `submodules/TelegramCore/Sources/TelegramEngine/Messages/DeleteMessages.swift`、`DeleteMessagesInteractively.swift`，保留既有单删/多选删除。
- **最小自实现**：`GroupOwnMessageDeletion.swift` / `GroupOwnMessageDeletionPolicy.swift` 的固定 peer/author、预览后确认、逐批重新验证、限流、ACK 和未知在途记账。N/S 对应两份删除文件与 T 相同，没有发现可直接复用的“严格本人作者 + 完整预览 + 逐批权限复验 + 未知在途”窄组件；不能将普通撤回消息说成已有同款安全批删。
- **不可迁移边界**：不能以搜索结果或 outgoing 单字段替代作者证明；不能套用全群历史删除、删除他人消息、无限重试、无确认 UI。继续分别约束群/私聊/超级群、仅自己/所有人、10,000 页、100 条/页、单 batch 在途。
- **验证/版权**：既有 `Tests/GroupOwnDeletePolicy` 与 Swift policy XCTest；静态门禁不证明实际 Telegram RPC 成功。本轮不删真实消息、不增第三方代码版权负担。

### 2. 设置中下载/上传两个“最大加速”开关

- **已有且确实借用 S 参数策略**：`Swiftgram/SGSimpleSettings/Sources/SimpleSettings.swift` 的 `getSGDownloadPartSize`（1 MiB 小文件阈值，512 KiB / 1 MiB）及 `getSGMaxPendingParts`（8 / 12），`FetchV2.swift` 参数接点与 `MultipartUpload.swift` 的两个 OR 开关。`HorizonTransferPolicy.swift` 已含 S 完整提交注释，并非本轮新发现后虚构移植。
- **独立实现而非复制**：本仓库自己的 Foundation 参数策略和两个布尔设置；最大下载 1 MiB / 12，上行仅复用 T 原有 `useLargerParts` / `increaseParallelParts` 参数。没有导入 SGSimpleSettings、服务端、帐号或 App Group。
- **刻意不照搬的差异**：S 还提高 CDN 并行；本项目保留 T CDN 128 KiB/原并行和 Rust 路径，不为复用弱化 CDN hash、secret、unknown size、forceNoBigParts、Premium 限制与取消状态机。缺省开/旧 medium 一次迁移是本项目需求，不冒称 S 原样行为。
- **验证/版权**：`Tests/HorizonTransfer/test_policy.py` 固定保护状态机 hash，`policy_tests.swift` 检验范围、阈值与迁移。性能提升仍须设备实测，不宣称突破服务端限速。S 新增模块授权未明，故仅参考参数/接点，未复制函数体。

### 3. 统一脱敏自动诊断与 Files 导出

- **先查 N/S**：N 的 `Nicegram/NGLogging/Sources/Logging.swift` 接受自由文本并写日志文件；S 的 `Swiftgram/SGLogging/Sources/SGLogger.swift` 与 `SGLoggingComposer/.../SGLoggingComposer.swift` 收集磁盘 log 文件。它们不是本项目“封闭词汇 + 不记录正文/身份/令牌 + 内存环 + 明确 Files 导出”的可替换实现，因此不移植原始日志或上传链。
- **实际复用**：项目既有 `SIWCDiagnostics` 和单个 `ChatGPTDiagnosticsView`（SwiftUI `FileDocument` / `.fileExporter`），API、导入、钱包、删除共享同一安全 ring。启动/传输附加报告仍受既有白名单约束。
- **本轮真实编译修复**：失败构建日志明确报 `ImportedProvidersView.swift:46:74: cannot find 'ChatGPTDiagnosticsView' in scope`；该类型在另一个 Swift module 中为 `private`。将既有 View、显式 initializer、`body` 公开给第二个包复用，未新造第二个导出器、未改 iOS 部署版本或删除诊断入口。不是猜测 iOS15 API 不可用。
- **验证/版权**：新增跨 module 可见性源门禁；CI 仍须重跑两个包 XCTest + Simulator 编译。160 条/24 错误、内存清除、不保证捕获全部 crash、无自动上传等边界未改。

### 4. API 中文自定义 provider / endpoint 与 Keychain 绑定

- **候选对照**：N `NGTranslate/.../NicegramTranslate.swift`、`GoogleTranslationEngine.swift`，S `SGTranslate/.../SGTranslate.swift`、`SGGTranslate/.../SGGTranslate.swift` 属于具体翻译后端/Google 等路径；未找到可直接安全采用的“用户自定义兼容地址 + 精确 endpoint-hash Keychain + 每文本确认”独立包。不能将第三方 AI/翻译产品名称当作相同隐私契约的证据。
- **实际复用/最小自实现**：复用项目已有 `TranslationProvider`、ephemeral transport、`TranslationSelection.validate` 和 Apple Security Keychain；中文原生 SwiftUI、base URL / full endpoint 显式模式、独立模型 ID、host/path 变更需重新输入 key 是本项目最小安全实现。保留 HTTPS、拒绝 userinfo/query/fragment/重定向、无 Cookie/cache、保护内容拦截与每文本同意。没有移植厂商 SDK 或代理凭据登录。
- **验证**：`TranslationTests.swift`、`Tests/ChatGPTIntegration`，设备钥匙串测试仅 synthetic，所有厂商 native 协议不等于 Chat Completions 兼容，不能泛化可用性。

### 5. Codex auth.json、Kelivo ZIP 多供应商与模型选择

- **已真实参考 C**：`codex-rs/login/src/auth/storage.rs`、`token_data.rs`、`oauth/client.rs`、`codex-rs/codex-api/src/endpoint/models.rs`、`endpoint/responses.rs`。复用现有 Swift 安全 transport 和 `ResponsesSSE`，按固定官方 host、公开 client_id、account header、models schema、显式 refresh grant 做独立窄适配；未复制 Rust。
- **已真实参考 K**：`lib/core/services/backup/backup_settings_validator.dart`、`lib/core/providers/settings_provider.dart` 的 ProviderConfig 序列化、`lib/core/services/auth/codex_request.dart`、`codex_client_version.dart`、`lib/core/services/api/providers/openai/openai_provider.dart`。复用现有 Keychain/传输/诊断；有限 ZIP reader 独立实现，仅 Apple zlib。N/S 的受检模块未发现同契约可移植组件，故不引入整仓/Flutter/Rust SDK。
- **本轮新增契约核验并实际修复**：K `lib/core/utils/provider_url.dart` 明言 URL editor normalization 不应用作保存配置迁移，发送时直接拼接保存 base 与 path。原导入器错误复用手填 API 的补 `/v1` 规则，会把裸域名 `/chat/completions` 改成 `/v1/chat/completions`。现保留保存的根路径、自定义前缀和版本，不增加 `/v1`，仍由原安全 URL 校验器拒绝不安全地址。
- **第二个实际契约修复**：K `lib/core/services/api/chat_api_helpers.dart`、`lib/core/services/model_override_payload_parser.dart` 与 ProviderConfig 证明 `apiModelId`、模型级 `headers` / `body` / `oauthProtocol` 不是显示信息。原导入器静默丢弃它们，可能发错误 model 或缺必需请求约束。现对启用模型有差异别名/模型级请求或协议覆盖的供应商明确计数跳过，malformed 活跃覆盖拒绝；不发送逻辑别名、不猜协议。普通显示覆盖、等值 apiModelId、空 headers/body、已禁用模型上的别名保持可导入；用户界面明确解释原因。本轮未扩展任意请求覆盖权限。
- **验证**：新增单个纯合成 ZIP 含 11 个供应商场景；XCTest 验证 6 个可导入端点、4 个 modelRouting 跳过、1 个非法覆盖，包含裸域名 Responses、显式 v1、自定义前缀、等值别名、禁用模型。Linux 增加 fixture/源契约回归；Swift 执行须 CI。本轮从未读取、输出、上传或提交真实 Kelivo ZIP。
- **限制**：严格两文件/2 MiB ZIP 子集；不保证导入所有 Kelivo 备份，不支持原生 Anthropic/Gemini/Vertex、未知 OAuth、任意代理/头体/多密钥。计划模型获取、导入、refresh、推理可用性彼此不等价；原 SIWC 独立保留。

### 6. 官方钱包余额语义

- **实际复用 T**：`submodules/TelegramUI/Components/Wallet/WalletScreen/Sources/WalletScreen.swift` 的 `engine.wallet.getState` / 官方 `Api.wallet.getState` 与 WalletCard，N/S 对应 WalletScreen 与 T 字节相同，未发现需要替换的第三方余额适配器。
- **最小修补**：保留官方余额来源和金额语义，仅避免 missing/loading/stale 显示为实时 0；fresh-success 前禁止 funding/send，辅助功能说不可用，日志只有固定类别。不能拿第三方 TON/机器人钱包余额替代此官方状态。
- **验证**：既有 diagnostics/settings 集成门禁；钱包服务真实返回、金额和交易必须设备验证。本轮无查用户资金、转账或权限模拟。保留 T 既有版权。

### 7. 禁用 TG 原生翻译（历史决定，2026-12-02 已被用户新指令取代）

- **实际复用 T 的原路径**：`Translate.swift`、`ChatControllerContentData.swift`、`ChatInterfaceStateContextMenus.swift`、`LocalizationListControllerNode.swift`、设置搜索目录。N/S 的额外 Google/翻译实现不是“关闭原生自动翻译”的兼容实现，不引入另一翻译服务。
- **最小策略门控**：保留现有设置/消息入口隐藏、自动订阅 nil、engine 无 RPC 的封闭门控；保留语言本地化、旧偏好与独立 AI/API 翻译。不是为复用推倒 UI，也不将隐藏按钮当作已经阻断网络。
- **验证**：既有 `Tests/XiaofeijiSettings` / `Tests/ChatGPTModelsRepair` 检查 UI、搜索和 engine；真实设备仍需验证旧自动翻译偏好的行为。

## 合规与后续边界

本轮没有新复制第三方受版权保护实现、导入完整 SDK、收集 Telegram session 或引入凭据代理，因此没有新增第三方实现代码的版权头需要移除/替换；所有既有版权头、依赖告知保留。参数/协议/文件格式参考与代码复制明确区分，但本文不是法律意见。若后续复制 S/N 新增实现，先取得可确认的文件级授权和作者版权；不能以 fork 继承 GPL 自动假设。若复制 C Apache-2.0 代码须保留 LICENSE/NOTICE 并评估 GPLv2-only 不兼容（本项目上游有 or-later 也不等于自动完成许可选择）；若复制 K AGPL 代码则须审查组合工程/对应源代码及适用网络交互义务，不能称“同为开源所以无影响”。发布 Telegram 派生二进制仍须满足 GPL 及逐依赖义务、品牌与 API 身份要求。

本轮 Linux 能验证源树、fixture、精确 SHA256 门禁、回归结构，不能执行 Xcode/Swift/iOS 或设备交互。两个包 XCTest、Simulator build、完整 unsigned app build 和真机 UI/RPC/服务可用性都是独立门槛，不以 Python 通过替代。

## 与 Codemagic 构建的关系

原唯一构建 `6b0eb31da22642e9eb590c42`（app `6b0d132c2dc397e752efbc48`）已经 **FAILED**，不是仍在排队。步骤完整日志约 190 KB，明确编译错误为上述 private 诊断 View 跨 module 不可见，exit 65；此前 Metal stub 已通过官方工具链下载恢复，不能误报它为终止根因。日志所构建源码为远端提交 `02f85f2cc8fbbac624b1c630985451ba6985f727`，本地起点提交 ID 不相同，后续必须核对完整 tree 而非仅看提交标题。

本轮有实际 Swift 修复而非纯文档；旧失败构建不会包含这些新更改。核对远端完整 tree 后，按最新授权才可启动下一次唯一原 M2 工作流，priority=0，机器、费用和安全门槛不变；不得把“已启动/排队”写成已生成成功安装包。最终提交、远端 tree 核验、新 buildID 与测试执行结果在交付记录中单列，本文不预写不存在的成功状态。

## 2026-12-02 Build19 合并修复补充（覆盖上文历史产品决定）

最新用户要求恢复Telegram官方翻译、移除全部自定义翻译UI、保留模型授权底层供独立OA助手复用。现将原集中策略设为true，原生五个RPC/整聊订阅/设置/搜索/长按动作恢复既有逻辑；未修改保存偏好、Premium、地区或服务端权限判断。自定义长按翻译与设置表单移除，旧SIWC登录页仍移除，原Keychain未静默清除。小飞机助手入口当前只是授权管理，不宣称已完成聊天/流式/工具。

本轮另参考上述同一Kelivo精确commit的provider_oauth.dart/provider_oauth_adapter.dart/provider_oauth_service.dart，核对camelCase凭据、ISO8601 expiry、官方JSON refresh grant和Bearer/account header。未复制Dart实现，license边界不变。Codex模型client_version由误用测试样例0.99.0修正为固定Kelivo bundled下限0.169.0，不伪装UA。

与上文历史轮次不同，本轮对用户授权提供的两份真实ZIP进行本机内存结构/CRC/schema/计数检查，无秘密回显/外发/提交。新包实际version45/0x808/32位signed descriptor，旧有限ZIP reader确定拒绝，新增同型纯合成fixture并安全支持descriptor/有限extra/comment/额外成员/目录，仍保留2MiB/100倍/64成员、路径、CRC、EOS、头一致性及重叠防护，实际ZIP64仍拒绝。详情和准确分类计数见PersonalTranslation/IMPORT-PROTOCOL-REVIEW.md。

诊断新增有限protocol/auth_kind/endpoint_class/skip_reason/archive_reason及头存在布尔值；HTTP401不等于令牌作废或无订阅，已知expiry只用作本地阻止过期访问，不自动刷新/重放/切换。真实在线可用性、Swift执行与设备界面均未验证。未推送、未启动workflow或收费/删除/交易测试。

## 2026-12-02 本轮助手组件与再次更新的翻译要求

用户最新“两个翻译都启用”覆盖上一节移除外部AI翻译动作的决定：TG官方翻译原API/权限不变；并列的AI翻译使用唯一助手provider/model、独立翻译prompt和逐次范围同意，不自动兜底或双发，不恢复旧SIWC页面。新增最小UIKit聊天源码、真正增量有界SSE/取消/完成验证、Telegram原生导航与主题配色、三个用户点选的本地只读投影工具及卡片外发同意。不是完整Telegram ChatController/ListView移植，也没有模型自动工具循环。详见 `PersonalTranslation/ASSISTANT-COMPONENT-REVIEW.md`（实际范围、固定开源契约、未执行的XCTest/Apple编译/设备测试）。网络主题工具未实现，后续以用户明确换肤任务为权限起点，免费安全校验后允许自动应用并可撤销，不再要求每次预览确认。

## Build20 三补丁统一整合记录（2026-12-03）

本次以生命周期补丁 `62224befac3873f2e27aa1fcb664d36e48df9656` 为基线，依次合入鉴权/删除 UI `bb2a001c67b82b3db7de154c367e74bec7afdd5a` 与 Minis 源码改编 `3f3c0bc70d9b0168eb8d61a9f7bdd8af9857aefe`。生命周期弹层所有者、离开取消、工具 generation、安全错误指引及真正 SSE consumer 的 coalescer.offer / validated final-flush 同时保留，没有用 ours/theirs 整文件覆盖。删除扫描/完成改 inline 可取消状态，仍经一次原生明确确认；本次没有真实删除。

从本次开始确有 Minis GPLv3 派生实现进入生产调用链，不再适用上文早期“未新复制第三方实现”的结论。固定官方源、逐字许可证、原文片段和修改说明见 `PersonalTranslation/MINIS-SOURCE-REUSE.md` 与 `ThirdParty/Minis/manifest.json`；Telegram 官方 GPLv2-or-later 授权依据仍保留在本文件 T 行。分发组合 covered work 须履行适用 GPLv3 的通知、对应源码、构建/安装材料等义务；全依赖闭包、渠道和安装信息审查未完成，**没有法律放行、没有发布授权结论**。

原 71 条受审路径全部保留，按最终内容重算已修改摘要，并显式增审新增生产、测试、许可、来源和既有执行证据文件；固定祖先与 resource/Metal/ZIP/MachO 门禁不删除、不放宽。原 Compiler Explorer 的七项 Swift 合成执行证据只针对合并前记录的输入 hash，合并后服务已有鉴权分支变动，不能把旧证据当作本次 Apple 编译或本次 Swift 执行。本次不再次外发代码/秘密，合成壳只离线组装；本机 Python 源/变异回归不等于 Swift XCTest、iOS 编译或设备行为。

未推送、未启动 CI/整包、未生成部分 IPA；置顶工具、模型只读工具循环和自动免费主题仍待其他补丁收齐后统一验收。本次未读取/请求真实模型凭据、钱包、计费或破坏性 RPC。

## Build20 原生置顶本机入口增量整合（2026-12-03）

在三补丁完整整合之后合入 `27b0a59328d17fa75b397b22d99a94b6596aa61d`。实际复用本仓 Telegram `ListViewItem/Node`、`TextNode.asyncLayout`、ChatList presentation/置顶背景与 pin artwork、现有导航 push；没有伪造 peer，也不是完整 peer-backed ChatListItem/ChatController。独立 namespace + AccountRecordId 仅本地标识；无云 pin、Postbox/消息/收藏写入，真实行顺序生成不变。固定官方 Telegram 源对照、原文 SHA256、GPLv2-or-later 来源与修改范围见 `Tests/LocalAssistantList/README.md`；没有为此复制未经授权第三方实现或增加 Minis 复用范围，原 GPLv3 分发审查门槛不变。

AccountContext 公共 requirement 配套 public 默认 nil 实现覆盖其他 conformer；TelegramUI 生产实现通过 SettingsUI 公共 factory 创建当前稳定性容器。只新增桥接，不复制/覆盖已有容器。搜索独立索引明确未实现，以全列表及普通文件夹固定本机行作为已声明的可发现回退，不宣称搜索可命中。原 85 精确 pin 全保留，增审 11 路径到 96；仅修改的文档、preflight、测试摘要重算。固定祖先和 CI 资源/Metal/ZIP/签名保护保持不变。

## 2026-12-03 受限只读循环统一合入审计

主树 `79b7b6bd8c726473d9039f17eb38146ae8f9a71c` 上仅一次合入 `118bce1c6bd3d6be78a126886ef1310208063490`（主树 cherry-pick `97c358f6c95`），无整文件 ours/theirs 覆盖，置顶17项源回归、生命周期 owner/generation、typed auth、Minis 生产 consumer 与 validated final flush、双翻译/钱包/导入边界全部保留。真正工具循环限本次明确同意的三工具不可变卡片，Responses/Codex 可用源码路径，CC工具wire尚未实现并在凭据/网络前拒绝；无实时任意设备读取、无写TG/钱包/账号权限。

只读模块为本仓独立实现；OpenMinis 仅既有 coalescer 的实际GPLv3窄改编继续复用，来源/版权/原文/许可/固定hash材料未改。没有导入完整Minis executor、iSH、agent、shell或新第三方库，无新增主题源复制；组合分发法律审查仍未放行。原96 pin全部保留，追加只读实现文档、模块、Swift测试、静态测试4路径至100，精确更新实际改变的摘要；固定祖先及生产资源/Metal/ZIP/签名门禁不变。

15个Python源测试文件通过（78项unittest与5个断言脚本）；批删完整runner仅源8项通过、后续因无swift失败，不能当SwiftPM通过。Minis离线assemble-only成功但未编译；没有把真实源码再次发往CE。八项新增只读XCTest、Apple/Simulator/TG真实类型图、设备及真实服务待统一验收。主题 agent E54114F9 未完成合入，仍不推送、不启动组件或整包、不产出部分IPA；不对真实账号、删除、费用、钱包或秘密执行验证。

合并后原生入口 Python 源回归扩充至 17 项通过（新增默认 conformer/public factory、真实 BUILD/XCTest 目标契约）。其余完整源回归通过；批删 run_tests.py 的 8 项源契约通过后因本机没有 swift 在执行 package XCTest 时停止，不能报告运行器整体通过。Minis 只离线组装，无外发执行；Apple SDK/真实模块 typecheck/九项 ChatListUITests/设备未验。未推送、未启动 CI、未生成 IPA，未访问真实 OA/删除/钱包/费用/权限。工具循环与主题独立开发仍待整合，一次完整交付规则不变。
