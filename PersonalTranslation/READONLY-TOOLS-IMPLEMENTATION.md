# 受限只读模型工具循环（2026-12-03；已合入，待统一验收）

基线：`c0458b693d31b374cc8bb8bc2d8fb4ca5d8ad8d0`，分支 `agent/readonly-tools`，独立 worktree `model-repair/readonly-tools`。已先读 `ASSISTANT-COMPONENT-REVIEW.md` 第46–85行冻结矩阵。未改主树、ChatList置顶文件、主题任务、凭据、workflow、受审摘要表；未推送、启动CI、生成IPA或向真实模型发请求。

## 当前实现与权限

不是 tools 按钮占位，也不是将模型工具当翻译消息：生产 `reply` 在明确收到 `AssistantToolGrant` 后进入真实 Responses SSE → arguments assembly → completed validation → batch permission/budget preflight → function_call_output → next Responses request。没有 grant 时保留原 text-only consumer，schema仍为空，模型无工具权限。

只允许固定三工具 `get_account_summary`、`get_app_info`、`get_safe_diagnostics`。每个 schema 为 strict 空对象，additionalProperties=false，无path、账号选择器、日志选择器、设备读取开关或命令参数。参数只接受去外围空白后的 `{}`，不容忍额外键、重复键、半截JSON、附加指令。call_id/item id有界、稳定；重复ID直接拒绝，不重命名绕过协议。

权限通过**事先批准的不可变投影快照**实现，而非给模型设备读回调：用户先在已有三本地工具中运行并看卡片（localInfo仍在主线程获取，诊断仍走既有受控ring/off-main投影）；点卡片选择“允许下次模型调用”；发送前再展示工具名和实际字段、供应商/域名/模型/对话范围并明确确认。本次最多三卡片，可任意子集。授权在发送消费、停止/离开/后台、供应商变更时清除。卡片仅分析路径仍隔离上下文。

模型调用只能返回已显示、已同意的那份固定快照，不再获取新数据；结果键集合及值域再次白名单检查。没有session、OTP、authkey、API hash、姓名/手机号/账号ID、Telegram历史、原始日志、任意文件/shell、发删消息、钱包或安全设置写权限。不因模型prompt要求而扩大范围。

最多3个工具轮、8次调用，参数单次1024字节，累计参数+结果64 KiB，模型续传body 256 KiB；原流1 MiB/frame/output边界保留。3工具轮后可接收第四个纯文本回答，若第四个仍请求工具则先拒绝整个batch，无第四轮结果。单次模型任务总超时180秒，保留transport 90/180秒超时；Task取消/离开/后台停止网络消费、禁止后续结果外发，generation屏蔽迟到UI。

终态必须是 `response.completed`、status=completed、无error/incomplete_details；增量参数必须与arguments.done及最终function_call对象完全一致。无completed、参数截断、refusal、failed、unknown tool/output、额外参数、重复ID、权限缺失、预算超出均不执行/不续传。不会把工具finish、EOF或部分assistant文字当成功加入history。已有Minis coalescer保留在两条消费路径，纯文本完成经严格finish后final flush，工具轮不是成功答案。

工具状态为现有聊天bubble，稳定ID=`generation.call_id`，不是Telegram数据库消息；回复停止标记通过stable row ID定位，预留最多8工具气泡，保持64行上限。没有引入新全屏页或新popover体系，沿用已有owner-scoped UIKit alert；TG原生菜单进一步替换及设备视觉验收仍由父级统一处理。

## Wire支持矩阵（不虚称全支持）

| wire | 普通文字 | 真实模型工具循环 |
|---|---|---|
| OA / 兼容 Responses | 原实现保留 | 新增真实function_call + function_call_output；要求标准added/delta/arguments.done/completed及完整最终对象 |
| Codex Responses | 原实现保留，已有固定endpoint/授权/headers不变 | 与Responses共用受限工具wire，store=false、完整input续传，不依赖服务端previous_response_id |
| Chat Completions | 原stop+[DONE]严格验证保留 | **未实现**；带grant在凭据读取/网络前拒绝；普通聊天tool_calls/legacy function_call仍拒绝，不伪装成功 |
| 非标准兼容网关 / 省略tool lifecycle或最终status | 不扩大原支持 | fail closed，不猜协议、不付费探测、不自动换供应商 |

## 测试事实

已在本机执行：

- `python3 Tests/AssistantChat/test_readonly_tool_boundaries.py`：8项静态边界回归通过；这是源码断言，不冒称Swift执行。
- `python3 Tests/AssistantChat/test_assistant_chat.py`：11项既有回归通过。
- `python3 Tests/AssistantChat/test_three_patch_integration.py`：4项既有整合回归通过。
- `python3 Tests/MinisReuse/run_swift_synthetic.py --assemble-only`：离线组装成功；未调用remote，无编译/运行结论。旧validation.json保留为历史证据，不能证明本次代码执行。

新增 `AssistantReadOnlyToolTests.swift` 八项XCTest（**未运行**）：真实生产toolLoop+逐字节SSE+双Responses/Codex wire及function_call_output；每一字节split与截断拒绝；prompt注入未知工具/额外参数拒绝且无续传；轮数/重复ID；整batch预检与8calls；私密投影/额外字段和值域；结果生成后取消不外发；预取消及不支持CC无网络。全部使用synthetic.invalid与内存fixture，不读Keychain，不访问真实用户数据或服务。

本机无Swift/Apple SDK；未宣称Swift类型检查、XCTest运行、iOS/Telegram原生依赖编译、真机/SSE服务联调通过。父级最终整合需统一执行这些，并验证180秒取消watchdog/真实URLSession终止、iPhone/iPad弹层和背景/离开/交互pop场景。

## 来源、许可和合并

固定官方OpenMinis：`1a71df0f381cefde80bf912b723de6f9831bc177`，GPLv3。已复查缓存 `AIChatViewModel+SSEStream.swift` 的工具stable ID、参数ring/preflight注释（约369–397、1478行）；参考其“增量展示与完整性校验/执行分离”，本适配更保守地拒绝重复ID，且不引入原工具executor、iSH、shell、任意文件权限。新增工具模块为本仓独立实现，不声称复制了ChatModels/完整Minis工具框架。已存在的实际衍生coalescer继续复用，原版权/固定源/hash/原文/完整GPLv3材料仍在 `MINIS-SOURCE-REUSE.md` / `ThirdParty/Minis/`；组合分发的GPLv3与全依赖法律审查边界不变，未法律放行整个IPA。

仅逐段合入三既有生产文件：service新增可选grant+watchdog+toolLoop，原consume/coalescer/safeFailure鉴权仍保留；streaming新增默认关闭的工具解析模式，默认聊天终态不变；controller新增卡片授权及stable tool bubble，不覆盖主树容器/置顶/主题。新增模块及XCTest由现有Bazel glob/SwiftPM自动纳入。若父级同文件已变化，应按diff/patch接线，禁止整文件覆盖。

主树已在 `79b7b6bd8c726473d9039f17eb38146ae8f9a71c` 上一次 cherry-pick 独立提交 `118bce1c6bd3d6be78a126886ef1310208063490`，合入提交 `97c358f6c95`。原96审计路径全部保留，追加本实现文档、只读模块、八项XCTest文件与静态边界测试4路径至100，精确更新实际改动摘要。组件 preflight 纳入只读静态边界；既有 PersonalTranslation SwiftPM 命令自动包含新增八项 XCTest，未启动执行。离线 Minis 壳已包含 AssistantReadOnlyTools 及对应三工具/请求敏感检查 stub，仅为组装，不是Swift编译或安全值域测试。CC工具wire未完成及Apple/设备/服务验收仍是明确剩余项；主题模块由 agent E54114F9 独立开发、尚未收齐，本轮不合主题。这不是“所有OA原生助手需求已完成”的交付声明；不推送、不启动组件/整包、不生成部分IPA、不再未经请求外发实际源码到CE。
