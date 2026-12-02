# Minis 实际源码复用：窄范围流式 UI snapshot 合并

修改日期：2026-12-02。此文档记录新增事实，不把此前 `ASSISTANT-COMPONENT-REVIEW.md` 中“本轮没有复制 Minis 源码”的历史陈述改写成“此前已经套用”。只有合并本提交后，才能对该版本说已实际改编调用 Minis 的一个组件；不是整套 Minis 助手。

## 固定来源与保留材料

- 仓库：https://github.com/OpenMinis/OpenMinis
- 固定提交：`1a71df0f381cefde80bf912b723de6f9831bc177`。
- 原路径：`src/ios/Agent/Chat/AIChatViewModel+SSEStream.swift`，改编第 685–718 行的长度分层 throttle / 短文本 newline fast-path；不是单凭概念重写后冒称复用。
- 原文件 SHA-256：`361994ad3ea7c01902fd02b4f97017ae5e8fc9438ae101ef39c756cc5123777c`。
- 原文件 Git blob SHA-1：`c13ef7a9c72cd87f35c49963bccf234832f5414c`。
- 原仓库 `LICENSE` 是 GNU GPL Version 3 完整文本；逐字保留于 `ThirdParty/Minis/LICENSE`（35149 bytes），SHA-256 `3972dc9744f6499f0f9b2dbf76696f2ae7ad8af9b23dde66d6af86c9dfb36986`。
- `ThirdParty/Minis/manifest.json` 保存精确来源/hash；`UPSTREAM-EXCERPT.swift.txt` 是上述 34 行的逐字原文，后缀不参与编译。
- 原 Swift 文件从 `import Foundation` / `import UIKit` 开始，没有个人版权头；没有凭空添加作者名字或把 FSF 的许可证文本版权错误地当成 Minis 源码版权。原 LICENSE 的全部通知未改动。改编文件显著标注固定来源、修改日期、修改范围及 `GPL-3.0-only`（保守按 GPLv3 处理，不凭空推断额外 or-later 授权）。
- 独立下载参考目录：`/var/minis/workspace/model-repair/minis-reference-1a71df0f381cefde80bf912b723de6f9831bc177/`。该目录不加入应用依赖，也不要求合并到主树。

## 实际进入生产路径的内容

新增 `Sources/ManualAITranslation/MinisAssistantStreamCoalescer.swift`，只依赖 Foundation。

真实调用链：原生 TG 助手 controller → `AssistantChatService.reply` → `consume` → `parser.feed` → `coalescer.offer` → 原有 `update(snapshot)` → 原有 TG UIKit 展示。完成时经过 `parser.finish` 与取消检查，再调用 `coalescer.finish(validatedText:)` 强制发布完整尾部。不是未调用的参考代码。

`AssistantChatService.swift` 是唯一修改的既有生产文件；不修改 AssistantChatCore、AssistantChatController、鉴权实现、原生 UI 或消息上下文。每次 consume 创建新的 value-type gate，互不共享状态。Bazel `PersonalTranslation/BUILD` 的 `Sources/ManualAITranslation/*.swift` glob 和 SwiftPM target 都自动纳入新组件。

保留的上游实质逻辑：

| 累计 Swift Character 数 | 最短发布时间间隔 |
|---|---|
| <500 | 0.20s |
| <2000 | 0.30s |
| <32000 | 0.50s |
| <64000 | 1.00s |
| <128000 | 1.50s |
| 其余 | 2.00s |

仅在累计长度 <5000、当前增量含换行且未发布长度 >=50 时启用 newline fast-path。长表格不能靠每个小 delta 的换行绕过分层限流。

适配改动：把依赖整个 AIChatViewModel / UIKit / Markdown / main actor 的内联条件提取成 Foundation value type；Date 墙钟换成可注入的 monotonic systemUptime；第一份非空快照立即发布；增加重复长度抑制、单次 finish 与 finish 后忽略迟到 offer。parser 仍然是唯一文本累计和协议验证所有者。多个 SSE event 共处一个网络 chunk 时以当前累计完整文本发布，并用这些 delta 是否包含换行判断 shortcut。

最终刷新不依赖间隔或 timer。协议截断、401、取消不能进入 validated-final 路径；早先已经显示的 partial 仍遵从既有 UI/上下文策略，本组件不擅自把 partial 提升为成功。

未移植：SwiftUI 整页、iOS26.2 / Swift6 特有 API、iSH、shell、文件浏览器、工具执行、重试/供应商回退、Markdown 引擎或第三方无许可源码。iOS15 所需的 Foundation/String/ProcessInfo API 均已存在。本组件不会新增权限或外发数据面。

## 合成回归与真实性边界

新增 `Tests/ManualAITranslationTests/MinisAssistantStreamCoalescerTests.swift` 的 7 项回归方法，检查：

1. 所有上游 tier 边界；
2. 合并、尾部强刷、重复 finish/迟到 delta；
3. 短文本换行快捷路径与 >=5000 长表格限流；
4. Unicode Character 计数和空快照；
5. **真实生产 consume + 真实 SSE parser + 真实改编 gate**：冻结时钟下 100 delta 只产生首个增量及最终两次回调，尾部 100 字符完整；62.5ms/增量的确定性时钟下，100 个 delta 产生 25 次增量 + 1 次 final，而原 50ms gate 会产生 100 次增量 + final（增量刷新减少 75%，不是设备帧率宣称）；
6. 截断和 401 fail closed，不伪造 final；
7. 增量 callback 内取消，真实消费任务抛 CancellationError，不再 final flush。

本地 iSH 无 Swift 编译器，未冒称在本机跑过 Xcode/SwiftPM/iOS 真机。使用 Compiler Explorer 的 `swift59`，参数 `-swift-version 5 -parse-as-library`，编译并执行上述测试方法；生产 coalescer / service / parser 从实际文件读取而非 Python 重写。测试壳只替换 XCTest assertion 包装、未使用的请求构建/凭据/provider 类型、未测试的 Responses 专用解包和真实网络 transport，后两者被设为 fatalError 以阻止意外访问。测试壳不读取 Keychain、环境 secret 或真实聊天。

命令：`python3 Tests/MinisReuse/run_swift_synthetic.py --remote`。`--remote` 显式选择把公开代码和合成 fixtures 交给外部编译器；没有默认 CI hook。结果和每个实际输入的 SHA-256 在 `Tests/MinisReuse/results/validation.json`。执行结果 code=0、stderr=[]、7 项方法全部通过。原始拼装源码和原始响应忽略进 Git，可自行重跑核验。

这不是完整 TG app 编译、XCTest runner 集成执行、设备生命周期/帧率验证或所有 wire 格式端到端验证；合并后的 macOS/iOS 构建与现有响应协议/取消全套测试仍须父级整合交付执行。未启动 CI，未推送，未交付单独 IPA。

## GPLv2-or-later 与 GPLv3 组合审查

在 TG 相关代码确为 GPL-2.0-or-later 的前提下，可选择 GPLv3 作为组合分发的共同许可版本，GPLv3 Minis 衍生部分不降为 GPLv2-only。保留原代码各自通知，组合 covered work 按 GPLv3 条件提供对应源码、构建/安装所需材料、修改通知和许可证；不能仍对外声称组合物整体只有 GPLv2-only。

这不是把现有每个库统一重授权。独立第三方依赖、附加例外、签名/安装信息和分发渠道（包括 App Store 条款）仍要逐项核验。本提交未审计整个 TG 依赖闭包，不能把窄模块兼容论证说成整个 IPA 已获法律放行。若某实际必须链接的 covered 部分只允许 GPLv2-only，则不得按本结论合并发布，须解决授权或撤去此衍生组件。

本 checkout 根 README 没有完整许可证版本声明、根 LICENSE 也不存在；本地 TelegramCore 的 GroupOwnMessageDeletion* 文件可见 GPL-2.0-or-later 标识，但这些局部标识不能单独证明整个 TG 树的版本授予。父级在最终分发前必须保全原 TG 官方 GPLv2-or-later 授权依据和全部第三方许可清单；这里基于委派所给 TG GPLv2-or-later 前提进行条件性兼容审查，不伪造全树许可核验。参考 GNU 官方 FAQ：https://www.gnu.org/licenses/gpl-faq.html#v2v3Compatibility 。

## 独立合并顺序

工作分支 `repair/build20-minis-stream`，隔离 worktree `/var/minis/workspace/model-repair/minis-stream`，基线 `62224befac3873f2e27aa1fcb664d36e48df9656`（建立时已提交稳定 HEAD，未 stash/reset 主树）。

建议父级先整合生命周期稳定性，再整合 flow-codex 鉴权，最后 cherry-pick 此窄组件提交。若 AssistantChatService 在前两步也有修改，只合并本提交的 gate 初始化、offer 和 validated final-flush 三处接线及可注入 clock；保留对方的生命周期/鉴权保护，不整文件覆盖。新增文件和许可材料可直接合并。交付同时附独立 wiring.patch，方便只对该服务做受控接线。合并后把旧组件审核文档补充为“此前未复制；本次开始真实复用此限定模块”，不要倒改历史。

## 2026-12-03 整合证据适用范围

独立提交 `3f3c0bc70d9b0168eb8d61a9f7bdd8af9857aefe` 已在生命周期与鉴权补丁之后合入；真实 consumer 接线保留，safeFailure 的受控鉴权分类也保留。`Tests/MinisReuse/results/validation.json` 原样保存，是合并前确已执行的外部合成证据；其 AssistantChatService 输入 hash 不再匹配合并后服务，不是本轮编译/执行成功证明。合成壳增加明确的未受测鉴权错误桩，以兼容新增类型，并提供 `--assemble-only` 供纯离线组装；本轮只执行该模式，不再次外发代码或请求外部 Compiler Explorer，也不更新旧执行结果伪造新证据。合成桩不替代独立 auth XCTest 或实际 app 模块链接。Apple XCTest/Simulator/完整 TG 编译与设备验收未执行；全依赖法律审查未完成，后续未完成主题收齐前不交付 IPA。
