# 本机 AI 助手与独立 AI 翻译（非官方）

最新指令同时保留两条独立翻译路径：Telegram 官方翻译仍走原API/原生界面、语言设置、整聊订阅与保存偏好，Premium/地区/服务端资格不变；消息菜单另列显式 `AI 翻译`，使用OA助手同一provider/model，在轻量sheet确认服务与本条原文范围后外发。无官方失败兜底、不双重发送。旧独立SIWC登录页不恢复，不再复制第二套供应商配置。

## 当前实际交付

小飞机入口已接入最小UIKit原生聊天气泡、输入/停止/provider-model picker，由Telegram原生ViewController导航与官方主题配色承载；不是完整ChatController/ListView移植，不伪造TG Peer。独立有界增量SSE服务不复用翻译prompt；只发送本窗口手写上下文。只读账号/App/HTTP受控计数卡片默认本地，点卡片逐次确认确切字段后才外发，且不加入普通聊天history。没有模型自动工具循环或写入能力。**这些是已写入源码的实现，不等于macOS编译、真机UI或真实模型请求已通过**。详见ASSISTANT-COMPONENT-REVIEW.md。

OA文件仅用于模型授权，不是Telegram登录session。导入支持Codex auth.json与有界Kelivo ZIP，具体支持/跳过矩阵、固定开源commit与license见IMPORT-PROTOCOL-REVIEW.md。不宣称全部厂商或全部OAuth可用。标准ZIP完整性、schema和本机过期时间都不证明服务端身份、订阅资格或请求成功。

保留独立供应商registry、设备ThisDeviceOnly不同步Keychain及原有安全翻译transport；聊天使用另建的无Cookie/缓存、拒绝重定向、1MiB总响应/256KiB事件/192KiB输出增量transport。Codex已知expiresAt过期会本地阻止访问请求，手动刷新需明确确认；无自动刷新/401重放/付费API兜底。对话仅驻内存，取消/失败不把部分内容加入上下文。

统一诊断只收固定枚举、HTTP/数量与头存在布尔值，不记录供应商实际名称、URL、token/JWT/accountID、原文件名或响应正文。真实用户备份不进入仓库/fixture/远端；测试仅使用synthetic凭据与mock transport。

## 安全边界与外观分期

默认不读取Telegram历史；账号投影仅当前上下文存在/Premium，应用投影仅数字version/build/system-major，诊断仅固定HTTP状态行计数，无身份/原始日志/文件路径。模型没有session/authkey/验证码/2FA/APIhash/token/私钥读取接口。手写文本的明显凭据模式本机阻断，但不能证明任意用户输入不含秘密。

没有TG发消息/删除/安全/设备授权/钱包/登录或任意文件执行工具。网络外观搜索/下载/应用本轮**尚未实现**，不返回假成功。后续仅在用户明确提出换肤任务后，允许自动查找/下载/应用免费兼容主题壁纸（无需每次确认）；必须HTTPS来源、hash/类型/大小校验、不执行JS/代码/IPA、不自动付费、保留上个主题可撤销。模型文字不能提升权限或自发换肤。

## 验证约束

Linux Python源代码/fixture门禁不能替代Apple SDK编译。下一次统一构建前必须在macOS运行：

```sh
cd PersonalTranslation
swift test
xcodebuild -scheme ManualAITranslation -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

真实Keychain测试只使用随机测试service与合成值。完整Telegram无签名设备构建、IPA和真机界面验证仍是独立门禁。仓库不提供Telegram API身份、签名材料或外部模型凭据；使用个人身份并遵守原有许可证。
