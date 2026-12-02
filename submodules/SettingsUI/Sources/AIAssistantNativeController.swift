import Foundation
import UIKit
import AsyncDisplayKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import ManualAITranslation

// Real Telegram navigation/presentation theme; no fake cloud chat or Telegram send capability.
final class AIAssistantNativeController: ViewController {
    private let context: AccountContext
    private var presentationData: PresentationData
    private var themeDisposable: Disposable?
    private var accountDisposable: Disposable?
    private var premium: Bool?
    private var chat: AssistantChatController?

    private static func colors(_ data: PresentationData) -> AssistantChatColors {
        AssistantChatColors(background: data.theme.list.plainBackgroundColor,
            incoming: data.theme.list.itemBlocksBackgroundColor,
            outgoing: data.theme.list.itemAccentColor.withAlphaComponent(0.16),
            text: data.theme.list.itemPrimaryTextColor, accent: data.theme.list.itemAccentColor)
    }
    init(context: AccountContext) {
        self.context = context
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
        self.displayNode = ASDisplayNode()
        let chat = AssistantChatController(colors: Self.colors(self.presentationData), localInfo: { [weak self] in
            AssistantLocalInfo(accountSelected: self != nil, premium: self?.premium,
                version: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "",
                build: Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "",
                systemMajor: ProcessInfo.processInfo.operatingSystemVersion.majorVersion)
        })
        self.chat = chat
        self.addChild(chat)
        self.displayNode.view.addSubview(chat.view)
        chat.didMove(toParent: self)
        self.displayNodeDidLoad()
    }
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        self.chat?.stop()
    }
    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        let top = self.navigationLayout(layout: layout).navigationFrame.maxY
        // Keyboard is handled once by the embedded UIKit keyboardLayoutGuide, not subtracted here.
        let bottom = layout.intrinsicInsets.bottom
        self.chat?.view.frame = CGRect(x: layout.safeInsets.left, y: top,
            width: max(0, layout.size.width - layout.safeInsets.left - layout.safeInsets.right),
            height: max(0, layout.size.height - top - bottom))
    }
}
