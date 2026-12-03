# 外观入口整合冻结矩阵

## 冻结输入与实际接线

- 主基线：`35e3b01e3967164037377d0c9be439568ffd2fee`，tree `5631712a2fdf441b1c0c9aa53c7f4c57cd41af15`。开始前主工作树 clean，无 index/cherry-pick 锁；保留既有窗口、Minis coalescer、ChatList 置顶、Responses/Codex readonly loop。
- 独立模块：`813fe1489bc239f21d25d0733fe877e1dd6c402c` 只 cherry-pick 一次。两份文档 patch 已逐 hunk 合入真实宿主/聊天控制器；三处因现有 stableID/readonly grant 不同的 hunk 手工增量合并，没有整文件覆盖。文档 patch 是原始基线交付记录，不可在已整合树重复 apply。
- 宿主创建账号绑定 `TelegramAppearanceTools(context:)` 并注入 `AppearanceUserTaskBridge`。真实路径：发送按钮 → 当前输入精确解析 → bridge → capability → engine 官方目录 → 安全候选 → backend accountManager 原生设置事务 → typed result → 本地结果气泡/撤销按钮。撤销按钮 → 独立 undo scope → 同一事务恢复并消费唯一快照。
- `AssistantChatService.swift`、只读 registry/schema/dispatcher、授权 owner/generation、Minis、其它工作树均未覆盖或修改。

## 功能矩阵（源码已接线，不等于 Apple 编译或设备验收）

| 入口/能力 | 本轮状态 | 边界 |
|---|---|---|
| 工具菜单四个中文命令 | WIRED | 只预填，必须用户按发送才授权 |
| `/换主题 [官方名称]` | WIRED | 官方结构化目录首个安全候选自动应用，不另弹确认 |
| `/找主题 [官方名称]` | WIRED, READ ONLY | 独立 findThemes intent；即使持有 capability 也不能升级 apply/undo |
| `/换壁纸` | WIRED | 官方 builtin/color/gradient 首个安全候选自动应用 |
| `/撤销外观`、结果卡撤销按钮 | WIRED | 单次原始快照，恢复主题/壁纸；保留无关设置 |
| 找到/已应用/失败/取消/撤销结果 | WIRED | 原生 typed state；找到了不等于已应用；结果不加入模型上下文 |
| 停止、后台、离开、跨账号 | WIRED | 撤 gate/operation，候选作废；稳定行 ID + appearanceGeneration；移除旧按钮，之后可用显式撤销命令读取持久快照 |
| 已提交后停止 | WIRED | 如实返回已应用，不宣称回滚；未提交取消不得写入 |
| 同步 callback/重入 undo | SYNTHETIC TEST SOURCE | capability 只保存当前 operation token，finish 撤权后允许新 undo turn |
| Responses/Codex 只读模型工具 | PRESERVED | 原只读快照 grant 和外发确认不变；外观权限不是 readonly grant |
| Codex 自然语言挑选皮肤的 typed registry/schema/dispatcher | NOT IMPLEMENTED | 本轮只有本地命令桥，不得宣称模型驱动自动换肤完成 |
| 普通自然语言、模型 JSON、网页、引文自造 scope | DENIED | 不作为可信授权来源；模型输出不触发解析或提交 |
| 任意互联网主题/猫咪皮肤/URL/文件/压缩包/付费内容 | UNSUPPORTED | 无下载、解包、购买、远端安装或消息写工具 |

后续模型桥必须只在用户已明确的 appearanceTurn 内注册严格 typed schema；参数不得含 source/scope/account/URL；候选 handle 仅当前 account/turn 有效；find-only 永不可升级写入。必须与本地 bridge 共用串行 owner/cancel 生命周期。该桥未实现，不能用已有只读 loop 或这次接线冒充完成；需最小 registry/dispatcher adapter，不能覆盖整个 service。

## 构建与真实 API 对照

- `PersonalTranslation/BUILD` 的 `Sources/ManualAITranslation/*.swift` 自动包含两份新增核心/桥 Swift；SwiftPM 源目录与测试目录自动发现，未新增依赖。
- 当前 `submodules/SettingsUI/BUILD` 只有 `SettingsUI` 主库，其 `Sources/**/*.swift` 包含 `Sources/Themes/TelegramAppearanceToolBackend.swift`，并已有 ManualAITranslation/TelegramCore/TelegramPresentationData/TelegramUIPreferences/SwiftSignalKit/AccountContext 直接依赖。**本 checkout 不存在独立 SettingsUIThemes target 或排除 Themes 的 glob**，不能假称修改了该目标；如果后续拆分，必须把后端和宿主保持同模块或显式开放访问及依赖。
- 核实 `TelegramEngineThemes.getChatThemes(accountManager:forceUpdate:onlyCached:) -> Signal<[TelegramTheme], NoError>` 与 `wallpapers(forceUpdate:) -> Signal<[TelegramWallpaper], NoError>`。
- 核实 renderer 同时有 dark/baseTheme 默认参数重载，调用显式 `makePresentationTheme(cloudTheme: theme, baseTheme: nil)`，另用 `makePresentationTheme(settings:)` 检查结构化设置。
- 核实 `AccountManagerModifier.getCurrent/getSharedData/updateSharedData`；`EngineDataBuffer = ValueBoxKey`；`EnginePreferencesEntry = PreferencesEntry`，公开 data、可失败 Encodable 初始化和 Decodable get；snapshot 类型是 Codable `PresentationThemeSettings`，不是编造 NetworkAPI。
- 核实 currentModeTheme/currentModeAutomaticThemeSwitchSetting（含 bubbleless）和主题/壁纸/自动夜间设置字段。取消 gate 和当前账号检查在同一串行事务内；编码成功后才保存/消费快照。

## 验证分层

- 原 18 项主题源码契约保留；另加 12 项整合源码契约，读真实宿主/聊天文件而不是只检查 patch。组件预检已调用两套。
- SwiftPM 自动发现原 12 项主题 capability/bridge XCTest；补强其中 find-only 不能在能力层升级的断言，数量仍 12。组件预检 `swift test --package-path PersonalTranslation --parallel` 覆盖这些测试。
- 后端也已加入 `xcrun swiftc -frontend -parse`；这只是语法门，不等于 TG graph typecheck。
- 本地环境无 Swift/Apple SDK，**未执行 Apple** 编译、XCTest 或设备 UI/引擎应用。源码测试不标记为 Swift 运行通过。
- 未请求凭据、未在用户设备切换主题、未调用收费服务/删消息、未推送/启动 CI、未生成任何 IPA。父级收齐 CC/Kelivo 后统一 Apple 验证与一次完整交付。
- 本地执行全部 17 套 `Tests/**/test_*.py`：通过（其中 unittest 108 项，另 5 套断言式源码门禁）；Swift/Apple 专用分支按原脚本明确 SKIP/NOT RUN。`git diff --check` 通过。
- 原 100 个 reviewed 源码 pin 全保留，仅更新实际改变的 3 个原文件 hash，精确追加 10 个主题新增文件/文档 patch/测试，共 110 pin。固定祖先、toolchain、资源/Metal/ZipInfo 门禁保持原值及原逻辑。
