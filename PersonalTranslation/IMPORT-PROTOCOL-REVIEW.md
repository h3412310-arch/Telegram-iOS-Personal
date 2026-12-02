# 导入与协议来源审阅（2026-12-01）

## 复用优先与许可证

首先复用本仓库已有的逐次文本确认、保护消息拦截、拒绝重定向/无 Cookie/无磁盘缓存的有限传输、精确 endpoint-hash 绑定的设备钥匙串及统一安全诊断。已有 `ResponsesSSE` 仅提升访问级别，Codex 与原 SIWC 共用同一个完成性/大小检查器；未删除原 SIWC。

小范围查阅而未导入任何第三方 SDK 或远端凭据代理：

- OpenAI Codex：`openai/codex@51957a2da59d330260046b92d5bed01b5a42d7b1`，根 LICENSE 已核查 Apache-2.0。契约证据：`codex-rs/login/src/auth/storage.rs`、`token_data.rs`、`auth/manager.rs`、`oauth/client.rs`；`codex-rs/model-provider-info/src/lib.rs`；`codex-rs/codex-api/src/endpoint/models.rs`、`endpoint/responses.rs`、`common.rs`。没有复制 Rust 实现或引入其依赖；用现有 Swift 安全传输独立实现有限协议适配；自定义翻译 UI 已按最新要求移除，底层留作助手复用。
- Kelivo：`Chevey339/kelivo@f622e5fe8d204a35d83d5d1d71bd09d8c6d19430`，根 LICENSE 已核查 AGPL-3.0。仅参考文件格式和协议事实：`lib/core/services/backup/backup_settings_validator.dart`、`lib/core/services/api/providers/openai/openai_provider.dart`、`lib/core/services/auth/codex_request.dart`、`codex_client_version.dart`、`lib/core/models/provider_oauth.dart`、`lib/core/services/auth/provider_oauth_adapter.dart`、`provider_oauth_service.dart`。不复制 Dart 代码，不移植其依赖、动态版本抓取、JWT 身份推断、工具历史或网络日志代码。独立的有限 ZIP 读取器仅依赖 Apple SDK 的 zlib。
- 本轮进一步固定核对 Nicegram `685332a0180955f6badf086cc4a3caf8974803bd` / Swiftgram `b460f1d8948e725331b34981cc2a563aeeae97fd` 的真实 tree、相关日志/翻译/传输/删除文件；没有找到可直接安全采用的窄范围 Codex/Kelivo 导入组件。根无 LICENSE 与 GitHub license=null 仅表示第三方新增模块授权未核实，不代表 Telegram 继承代码无许可证。逐功能参考/复用及许可决策见根 `OPEN_SOURCE_REUSE_AUDIT.md`；不复制许可未确认的实现或整仓引入 SDK。

没有直接复制上述项目的受版权保护实现，无新增第三方源代码再分发，故无新增第三方代码版权告知文件。来源固定在本文。新增代码使用现有仓库许可；实际再分发仍遵从 Telegram 项目原有许可义务。

## 实际协议边界

- Kelivo ZIP 在内存中读取必需根文件 `settings.json`、`manifest.json`；允许总数2至64个安全额外成员、目录、有限格式注释和非ZIP64 extra字段。压缩包/累计解压最大2 MiB、压缩比不超过100，拒绝重复/穿越/绝对路径/符号链接、加密、跨磁盘、ZIP64、非连续/重叠记录和中央/本地头不一致；仅 stored/raw deflate，必须完整流结束、精确字节数及 CRC 正确。不落盘解压。支持32位带签名/无签名data descriptor，版本45本身不等于ZIP64；遇到实际ZIP64字段仍明确拒绝。有限archive_reason区分member/version/zip64/flags/compression/size/structure/descriptor/crc，不记录具体路径。
- `provider_configs_v1` 为 JSON 字符串内的供应商字典；最多64供应商，最多1024模型/供应商，保存总模型最多2048，元数据最多512 KiB。尊重供应商顺序、停用模型、协议选择。供应商名称用生成的本地标签，模型覆盖的显示/推理/工具偏好不移植且界面明确说明。
- 支持 API Key 的 OpenAI Chat Completions / JSON Responses；`useResponseApi` 独立决定 Responses，不把保留的 `chatPath=/chat/completions` 当成覆盖它。按 Kelivo `core/utils/provider_url.dart` 的已保存 URL 契约拼接，不套用编辑器补 `/v1` 的迁移。逐个检查启用模型的 `modelOverrides`：差异 `apiModelId`、非空 `headers`/`body`/`oauthProtocol` 明确跳过供应商，非法覆盖拒绝；等值别名、纯显示覆盖及已禁用模型不误伤。证据包括 `core/providers/settings_provider.dart`、`core/services/api/chat_api_helpers.dart`、`core/services/model_override_payload_parser.dart`，均固定在上述 Kelivo commit。仅 HTTPS，无 userinfo/query/fragment，自定义头/体、代理、多密钥、服务帐号暂不支持，预览固定原因逐类计数。
- Codex `auth.json` 仅支持默认/`chatgpt` 的 access/refresh/account/id_token 结构；`apikey` 明确作为独立 OpenAI API。未知 auth_mode / OAuth 不猜测。若有 oauth_provenance，issuer/client_id 必须为本实现核实的官方授权来源；不从 JWT 声明猜权威或信任身份。
- Codex 只访问 `https://chatgpt.com/backend-api/codex`：`GET /models?client_version=0.169.0`（固定Kelivo bundled稳定契约下限；旧0.99.0来自Codex测试样例，不冒充官方客户端UA），仅 `models`/`visibility=list`/有限 slug；`POST /responses`，Bearer + ChatGPT-Account-Id，`store=false`、`stream=true`、单段文本，完整 SSE 完成后才显示结果。不是 SIWC 的 /v1/models。
- 手动显式确认刷新仅访问 `https://auth.openai.com/oauth/token`，JSON grant_type=refresh_token、官方公开 client_id、refresh_token。轮换令牌保存到同一供应商/端点钥匙串。无定时自动刷新、401重放、隐式重试、私有Cookie或付费API兜底；不验证或展示JWT身份声明。刷新服务器已执行但取消/保存失败可能使旧凭据失效，须重新导入最新文件。
- 原生 Anthropic/Gemini/Vertex、其他 OAuth、需要自定义路由/头/体/代理/多密钥者明确不支持；不宣称支持所有厂商所有格式。需区域/组织特殊参数者不猜测，失败后停下查看诊断。

## 保存、选择与诊断

导入先本机预览协议/域名/数量/固定跳过原因，用户确认后才存设备解锁可用、ThisDeviceOnly、不同步的钥匙串。每个随机本地供应商ID与精确端点共同隔离。列表持久化仅供应商配置、模型列表及每个供应商独立所选模型；不持久化原文件、邮箱、session、JWT声明或 token 到 UserDefaults。支持多个供应商切换及各自模型选择/手填，删除当前供应商不会静默回退到别的服务。

统一诊断只记录固定事件/错误类别、HTTP和有限数量，不含文件名、token、claims、URL、身份或正文。导入成功不是请求成功，获取模型不是推理通过。界面明确区分这些状态。真实用户ZIP只在本机做未回显值的schema检查；合成fixtures、mock transport和本机测试钥匙串用于测试，没有真实外发请求、收费测试、删消息或钱包交易。

## 验证状态约束

Linux Python源代码/fixture门禁不替代Swift执行。CI必须运行整个ManualAITranslation XCTest、iOS Simulator组件编译与既有完整unsigned设备构建；任何未通过或仍运行阶段均不得标为IPA成功。来源审阅不等于任何真实帐号资格或服务可用性验证。

## Build19 后的合并排错（2026-12-02）

- 已有picker日志的Selected/ReadSucceeded证明选取读取路径已成功，不能再归因为Files打不开。
- 用户两份真实备份只在本机检查结构、CRC、字段分类与过期计数；不输出或提交任何真实名称/URL/token/JWT/accountID/正文/备份样本，不使用真实凭据联网。两包都能通过标准ZIP CRC检查及Kelivo根schema检查。旧合并包为23供应商；新备份为26供应商，version45、flags=0x808、局部头CRC/尺寸为0、16字节32位带签名descriptor，这与旧reader的flags/version/无descriptor条件确定不兼容。仅用纯合成内容复现该结构。
- 旧合并包按现映射2个Codex OAuth可导入；跳过21=disabled13/unknown_oauth2/invalid_endpoint5/native_protocol1。新包解除归档不兼容后按同映射2个Codex OAuth可导入；跳过24=disabled16/unknown_oauth1/invalid_endpoint6/native_protocol1。不是所有23/26个供应商都受支持。
- 两包可导入的Codex OAuth，各2个：旧包本机expiresAt已过期、新包未到期；离线未验签JWT exp也分别是2个过期/2个未到期。未验签声明不是可信身份或远端资格证据，仍不能称全部OA文件无效或称新包请求必定成功。刷新令牌是opaque，不能由访问令牌exp推断其远端有效性。
- Kelivo字段accessToken/refreshToken/accountId/expiresAt/requiresLogin与固定提交匹配。已增加expiresAt的Keychain保存和已知过期访问请求本地阻止；不自动刷新。明确手动刷新仍可使用refresh token，只有完整成功响应才能保存轮换令牌/新expiry；失败不改旧记录。未知expiry不猜测JWT身份。
- 固定Codex刷新URL/JSON grant/client_id、Bearer+ChatGPT-Account-Id和Codex模型/Responses路径与参考一致，没有证据证明build19的401由缺头/错误token类型导致。新增有限protocol/auth_kind/endpoint_class、authorization_present/account_present与skip_reason计数，区分401认证、403权限、404/405/501路径、429限制、5xx服务端错误；跨模块TranslationFailure不再落入unclassified_failure。绝不解析或记录远端错误正文。
- 用户最新产品要求优先：恢复Telegram官方翻译的已有设置/搜索/消息菜单/整聊订阅与5个RPC入口，保留其原偏好和Premium/地区/服务端资格限制；移除自定义AI/API翻译UI和消息动作。OA导入/模型/Keychain/受控诊断迁至小飞机AI助手授权入口，不静默清除旧凭据。旧独立SIWC登录页面不恢复。助手聊天/工具尚未接入，不能把授权管理页称为已完成聊天窗口。
- Linux仅运行源/合成fixture门禁；Swift/XCTest及iOS完整编译尚待Apple环境。没有推送、workflow或真实服务资格测试。
