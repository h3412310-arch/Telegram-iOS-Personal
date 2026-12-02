import Display

public extension SharedAccountContext {
    /// Non-app contexts (previews and composer test harnesses) have no assistant UI.
    /// The production SharedAccountContextImpl provides the real implementation.
    func makeLocalAIAssistantController(context: AccountContext) -> ViewController? {
        return nil
    }
}
