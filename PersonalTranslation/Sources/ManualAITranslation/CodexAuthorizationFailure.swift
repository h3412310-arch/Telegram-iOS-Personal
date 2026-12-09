import Foundation
import ChatGPTTranslation

// Only a closed classification escapes the response reader. No raw message/body.
struct CodexAuthorizationFailure: Error {
    let code: SIWCAuthCode
    let endpoint: SIWCImportedEndpoint
    var guidance: String {
        if endpoint == .oauthRefresh {
            switch code {
            case .refreshExpired, .refreshReused, .refreshInvalidated, .refreshInvalid, .invalidGrant:
                return "刷新授权已被服务器拒绝。请在原授权来源重新登录，再到“小飞机 → AI 翻译授权”重新导入最新文件；不要连续刷新同一份旧凭据。未重放翻译或切换供应商。"
            default:
                return "刷新未获授权。请核对导入来源，必要时重新登录并导入最新文件；未自动重试。"
            }
        }
        if code == .tokenExpired {
            return "服务器提示访问授权已过期。请到“小飞机 → AI 翻译授权”选中原供应商，明确确认手动刷新一次，或重新导入最新授权。原请求未重放，也未切换供应商。"
        }
        return "HTTP 401：授权请求被拒绝。请到“小飞机 → AI 翻译授权”核对原供应商；可明确确认手动刷新一次，或重新登录后导入最新授权。此状态不能单独证明过期原因。未重放或切换供应商。"
    }
}
