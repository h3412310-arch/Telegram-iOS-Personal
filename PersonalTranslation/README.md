# 本机 AI 助手授权底层（非官方）

Telegram 官方翻译已按最新产品要求恢复：原生消息翻译界面、语言设置与搜索、整聊订阅及引擎入口沿用官方逻辑和保存偏好，不绕过Premium/地区/服务端资格。自定义AI/API/Codex翻译设置、全屏翻译预览及消息长按AI翻译动作已移除。旧独立SIWC登录翻译UI不恢复。

## 当前实际交付

小飞机的AI助手入口目前只提供本机授权文件导入、供应商/模型选择、显式手动Codex模型请求/刷新与统一安全诊断；**原生聊天窗口、逐字流式回复、账号/应用读取卡片和工具执行尚未实现**。不把占位入口当作聊天功能。不会自动读取Telegram历史、发送文本或因原生翻译失败切换外部服务。

OA文件仅用于模型授权，不是Telegram登录session。导入支持Codex auth.json与有界Kelivo ZIP，具体支持/跳过矩阵、固定开源commit与license见IMPORT-PROTOCOL-REVIEW.md。不宣称全部厂商或全部OAuth可用。标准ZIP完整性、schema和本机过期时间都不证明服务端身份、订阅资格或请求成功。

保留独立供应商registry、设备ThisDeviceOnly不同步Keychain、拒绝重定向/无Cookie/无磁盘缓存的有限传输、Codex Responses完成性SSE解析和统一诊断，供后续助手复用。此次UI移除不清除旧保存凭据。Codex已知expiresAt过期会本地阻止访问请求，手动刷新需明确确认；无自动刷新/401重放/付费API兜底。

统一诊断只收固定枚举、HTTP/数量与头存在布尔值，不记录供应商实际名称、URL、token/JWT/accountID、原文件名或响应正文。真实用户备份不进入仓库/fixture/远端；测试仅使用synthetic凭据与mock transport。

## 后续助手安全边界（待实现）

使用Telegram原生navigation/list/chat组件提供独立本机会话，不写入或伪造Telegram账号聊天。默认账号摘要/应用信息/受控诊断仅本地脱敏卡片；读取聊天与发送模型前明确选范围和字段，不默认全历史。模型不获得session/authkey/验证码/2FA/APIhash/token/私钥。

账号、消息、隐私安全、设备授权、钱包首版只读，不提供模型发送/删除/支付/登录执行权限。受控执行只允许外观主题/壁纸搜索、预览、下载与用户确认应用，复用官方theme engine，校验HTTPS/来源/大小/hash/文件类型/重定向；不执行代码/JS/dylib/IPA，不自动购买。预览不应用，持久化深浅色和原主题并支持恢复。Codex候选URL或工具请求不是用户授权，所有工具都有固定schema/能力白名单和本地确认。

## 验证约束

Linux Python源代码/fixture门禁不能替代Apple SDK编译。下一次统一构建前必须在macOS运行：

```sh
cd PersonalTranslation
swift test
xcodebuild -scheme ManualAITranslation -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

真实Keychain测试只使用随机测试service与合成值。完整Telegram无签名设备构建、IPA和真机界面验证仍是独立门禁。仓库不提供Telegram API身份、签名材料或外部模型凭据；使用个人身份并遵守原有许可证。
