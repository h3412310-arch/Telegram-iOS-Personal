import Foundation

// Fail-closed heuristic for obvious pasted credentials and login codes in a selected message.
// Kept after the standalone AI assistant was removed; used only by explicit AI translation.
enum SensitiveText {
    static func contains(_ text: String) -> Bool {
        let pattern = #"(?i)(-----BEGIN [A-Z ]*PRIVATE KEY|\bBearer\s+[A-Za-z0-9._~+/=-]+|\bsk-[A-Za-z0-9_-]{12,}|\b(?:access_token|refresh_token|auth_key|authkey|api_hash|api_key|session_string|private_key|two_factor_password)\b\s*[\"':=]|login code|verification code|one[ -]time password|two[ -]step verification|验证码|驗證碼|登录码|登入碼|两步验证|兩步驗證)"#
        return text.range(of: pattern, options: .regularExpression) != nil
    }

    static func translationFailure(_ error: Error) -> String {
        switch error {
        case is CancellationError: return "已停止；未自动重试。"
        case let failure as CodexAuthorizationFailure: return failure.guidance
        case TranslationFailure.unauthorized: return "HTTP 401：授权请求被拒绝；未自动刷新、重放或切换供应商。请到“小飞机 → AI 翻译授权”核对原供应商。"
        case TranslationFailure.credentialExpired: return "本机记录的访问授权已过期或即将到期，未发送请求。请到“小飞机 → AI 翻译授权”刷新或重新导入。"
        case TranslationFailure.forbidden: return "HTTP 403：权限或资格不足。"
        case TranslationFailure.rateLimited: return "HTTP 429：频率或额度受限；未自动重试。"
        case TranslationFailure.missingKey: return "缺少本机凭据。"
        case TranslationFailure.blocked: return "该内容不允许外发翻译。"
        default: return "请求失败或未完整结束；未自动重试或收费兜底。"
        }
    }
}
