import Display
import AccountContext

/// Public factory only: keep the container's implementation internal to SettingsUI.
/// Called by TelegramUI's SharedAccountContextImpl, never imported by ChatListUI.
public func makeNativeLocalAIAssistantController(context: AccountContext) -> ViewController {
    return AIAssistantNativeController(context: context)
}
