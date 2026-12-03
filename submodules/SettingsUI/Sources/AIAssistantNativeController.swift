import Foundation
import UIKit
import AsyncDisplayKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import ManualAITranslation
import ChatGPTTranslation

// Real Telegram navigation/presentation theme; no fake cloud chat or Telegram send capability.
final class AIAssistantNativeController: ViewController {
    private let context: AccountContext
    private var presentationData: PresentationData
    private var themeDisposable: Disposable?
    private var accountDisposable: Disposable?
    private var premium: Bool?
    private var chat: AssistantChatController?
    private let appearanceTools: TelegramAppearanceTools

    private static func colors(_ data: PresentationData) -> AssistantChatColors {
        AssistantChatColors(background: data.theme.list.plainBackgroundColor,
            incoming: data.theme.list.itemBlocksBackgroundColor,
            outgoing: data.theme.list.itemAccentColor.withAlphaComponent(0.16),
            text: data.theme.list.itemPrimaryTextColor, accent: data.theme.list.itemAccentColor)
    }
    init(context: AccountContext) {
        self.context = context
        self.appearanceTools = TelegramAppearanceTools(context: context)
        self.presentationData = context.sharedContext.currentPresentationData.with { $0 }
        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationData: self.presentationData))
        self.title = "AI 助手"
        self.navigationItem.backBarButtonItem = UIBarButtonItem(title: self.presentationData.strings.Common_Back, style: .plain, target: nil, action: nil)
        self.themeDisposable = (context.sharedContext.presentationData |> deliverOnMainQueue).start(next: { [weak self] data in
            guard let self else { return }
            self.presentationData = data
            self.navigationBar?.updatePresentationData(NavigationBarPresentationData(presentationData: data), transition: .immediate)
            self.statusBar.statusBarStyle = data.theme.rootController.statusBarStyle.style
            self.chat?.updateColors(Self.colors(data))
        })
        // Read-only local engine projection; never expose the peer object or its identity to the package.
        self.accountDisposable = (context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: context.account.peerId)) |> deliverOnMainQueue).start(next: { [weak self] peer in
            self?.premium = peer?.isPremium
        })
    }
    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    deinit { self.themeDisposable?.dispose(); self.accountDisposable?.dispose() }
    override func loadDisplayNode() {
        // Display.ViewController.loadView reads displayNode BEFORE assigning self.view.
        // Do not add/load UIKit children from this getter's loadDisplayNode callback.
        let node = ASDisplayNode()
        node.backgroundColor = self.presentationData.theme.list.plainBackgroundColor
        self.displayNode = node
        self.displayNodeDidLoad()
    }
    override func viewDidLoad() {
        super.viewDidLoad()
        guard self.chat == nil else { return }
        ChatGPTServices.authorization.diagnostics.record(.assistantOpen)
        let chat = AssistantChatController(colors: Self.colors(self.presentationData), localInfo: { [weak self] in
            AssistantLocalInfo(accountSelected: self != nil, premium: self?.premium,
                version: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "",
                build: Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "",
                systemMajor: ProcessInfo.processInfo.operatingSystemVersion.majorVersion)
        })
        chat.appearanceTaskBridge = AppearanceUserTaskBridge(capability: self.appearanceTools.capability)
        self.chat = chat
        self.addChild(chat)
        self.view.insertSubview(chat.view, at: 0)
        chat.view.frame = self.view.bounds
        chat.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        chat.didMove(toParent: self)
    }
    override func dismiss(animated flag: Bool, completion: (() -> Void)? = nil) {
        // Display's UIKit override filters this controller out of the Telegram stack.
        // UIKit modal cleanup must only remove our owned overlay, never pop the chat.
        if let chat = self.chat { chat.dismissUIKitOverlay(animated: flag, completion: completion) }
        else { completion?() }
    }
    override func viewWillLeaveNavigation() {
        super.viewWillLeaveNavigation()
        self.appearanceTools.capability.endTurn()
        self.chat?.leaveNavigation()
    }
    override var shouldAutomaticallyForwardAppearanceMethods: Bool { return false }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        guard !self.ignoreAppearanceMethodInvocations() else { return }
        self.loadViewIfNeeded()
        // Telegram NavigationContainer invokes appearance methods directly, rather than
        // UIKit's parent begin/endAppearanceTransition. Forward to the UIKit child explicitly.
        self.chat?.beginAppearanceTransition(true, animated: animated)
    }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !self.ignoreAppearanceMethodInvocations() else { return }
        self.chat?.endAppearanceTransition()
    }
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        guard !self.ignoreAppearanceMethodInvocations() else { return }
        self.chat?.beginAppearanceTransition(false, animated: animated)
        self.chat?.stop()
        self.appearanceTools.capability.endTurn()
    }
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        guard !self.ignoreAppearanceMethodInvocations() else { return }
        self.chat?.endAppearanceTransition()
    }
    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        let top = self.navigationLayout(layout: layout).navigationFrame.maxY
        // The UIKit child's keyboardLayoutGuide already tracks the bottom safe area and
        // keyboard. Do not subtract intrinsicInsets.bottom here a second time.
        self.chat?.view.frame = CGRect(x: layout.safeInsets.left, y: top,
            width: max(0, layout.size.width - layout.safeInsets.left - layout.safeInsets.right),
            height: max(0, layout.size.height - top))
    }
}
