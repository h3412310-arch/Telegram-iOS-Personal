import Foundation
import UIKit
import AsyncDisplayKit
import Display
import SwiftSignalKit
import TelegramPresentationData
import ItemListUI

/// A real ListView conversation-shaped row, not a navigation/header button and not
/// a ChatListItem backed by a fabricated EnginePeer. Uses the same native node,
/// text layout, presentation data and pin artwork as Telegram's list rows.
final class ChatListLocalAssistantItem: ListViewItem {
    let presentationData: ChatListPresentationData
    let enabled: Bool
    let action: () -> Void
    var selectable: Bool { return self.enabled }
    var neighborDescriptor: AnyEquatable { return AnyEquatable.noNeighborInfluence }

    init(presentationData: ChatListPresentationData, enabled: Bool, action: @escaping () -> Void) {
        self.presentationData = presentationData
        self.enabled = enabled
        self.action = action
    }

    func selected(listView: ListView) {
        listView.clearHighlightAnimated(true)
        if self.enabled { self.action() }
    }

    func nodeConfiguredForParams(async: @escaping (@escaping () -> Void) -> Void, params: ListViewItemLayoutParams, synchronousLoads: Bool, neighbors: ListViewItemNeighbors, completion: @escaping (ListViewItemNode, @escaping () -> (Signal<Void, NoError>?, (ListViewItemApply) -> Void)) -> Void) {
        async {
            let node = ChatListLocalAssistantItemNode()
            let (layout, apply) = node.asyncLayout()(self, params)
            node.contentSize = layout.contentSize
            node.insets = layout.insets
            Queue.mainQueue().async {
                completion(node, { (nil, { _ in apply() }) })
            }
        }
    }

    func updateNode(async: @escaping (@escaping () -> Void) -> Void, node: @escaping () -> ListViewItemNode, params: ListViewItemLayoutParams, neighbors: ListViewItemNeighbors, animation: ListViewItemUpdateAnimation, completion: @escaping (ListViewItemNodeLayout, @escaping (ListViewItemApply) -> Void) -> Void) {
        Queue.mainQueue().async {
            guard let node = node() as? ChatListLocalAssistantItemNode else { return }
            let makeLayout = node.asyncLayout()
            async {
                let (layout, apply) = makeLayout(self, params)
                Queue.mainQueue().async { completion(layout, { _ in apply() }) }
            }
        }
    }
}

private final class ChatListLocalAssistantItemNode: ListViewItemNode {
    private let avatarNode = ASImageNode()
    private let titleNode = TextNode()
    private let subtitleNode = TextNode()
    private let pinNode = ASImageNode()
    private let separatorNode = ASDisplayNode()
    private var theme: PresentationTheme?

    required init() {
        super.init(layerBacked: false)
        self.isAccessibilityElement = true
        self.accessibilityLabel = LocalAssistantListPolicy.title
        self.accessibilityValue = "本机固定置顶，对话不写入 Telegram"
        self.accessibilityTraits = .button
        self.avatarNode.displaysAsynchronously = false
        self.pinNode.displaysAsynchronously = false
        self.titleNode.isUserInteractionEnabled = false
        self.subtitleNode.isUserInteractionEnabled = false
        self.addSubnode(self.avatarNode)
        self.addSubnode(self.titleNode)
        self.addSubnode(self.subtitleNode)
        self.addSubnode(self.pinNode)
        self.addSubnode(self.separatorNode)
    }

    override func layoutForParams(_ params: ListViewItemLayoutParams, item: ListViewItem, neighbors: ListViewItemNeighbors) {
        guard let item = item as? ChatListLocalAssistantItem else { return }
        let (layout, apply) = self.asyncLayout()(item, params)
        self.contentSize = layout.contentSize
        self.insets = layout.insets
        apply()
    }

    override func setHighlighted(_ highlighted: Bool, at point: CGPoint, animated: Bool) {
        super.setHighlighted(highlighted, at: point, animated: animated)
        guard let theme = self.theme else { return }
        self.backgroundColor = highlighted ? theme.chatList.pinnedItemHighlightedBackgroundColor : theme.chatList.pinnedItemBackgroundColor
    }

    func asyncLayout() -> (ChatListLocalAssistantItem, ListViewItemLayoutParams) -> (ListViewItemNodeLayout, () -> Void) {
        let makeTitle = TextNode.asyncLayout(self.titleNode)
        let makeSubtitle = TextNode.asyncLayout(self.subtitleNode)
        return { [weak self] item, params in
            let data = item.presentationData
            let scale = data.fontSize.itemListBaseFontSize / 17.0
            let left = params.leftInset + 80.0
            let width = max(1.0, params.width - left - params.rightInset - 36.0)
            let (titleLayout, titleApply) = makeTitle(TextNodeLayoutArguments(
                attributedString: NSAttributedString(string: LocalAssistantListPolicy.title, font: Font.semibold(floor(17.0 * scale)), textColor: data.theme.chatList.titleColor),
                backgroundColor: nil, maximumNumberOfLines: 1, truncationType: .end,
                constrainedSize: CGSize(width: width, height: .greatestFiniteMagnitude),
                alignment: .natural, cutout: nil, insets: UIEdgeInsets()))
            let (subtitleLayout, subtitleApply) = makeSubtitle(TextNodeLayoutArguments(
                attributedString: NSAttributedString(string: LocalAssistantListPolicy.subtitle, font: Font.regular(floor(15.0 * scale)), textColor: data.theme.chatList.messageTextColor),
                backgroundColor: nil, maximumNumberOfLines: 2, truncationType: .end,
                constrainedSize: CGSize(width: width, height: .greatestFiniteMagnitude),
                alignment: .natural, cutout: nil, insets: UIEdgeInsets()))
            let height = max(76.0, titleLayout.size.height + subtitleLayout.size.height + 23.0)
            let layout = ListViewItemNodeLayout(contentSize: CGSize(width: params.width, height: height), insets: UIEdgeInsets())
            return (layout, {
                guard let self else { return }
                let _ = titleApply()
                let _ = subtitleApply()
                if self.theme !== data.theme {
                    self.avatarNode.image = Self.catAvatar(color: data.theme.list.itemAccentColor)
                    self.pinNode.image = PresentationResourcesChatList.badgeBackgroundPinned(data.theme, diameter: 20.0)
                }
                self.theme = data.theme
                self.backgroundColor = data.theme.chatList.pinnedItemBackgroundColor
                self.alpha = item.enabled ? 1.0 : 0.55
                self.accessibilityTraits = item.enabled ? .button : [.button, .notEnabled]
                self.avatarNode.frame = CGRect(x: params.leftInset + 10.0, y: floor((height - 60.0) / 2.0), width: 60.0, height: 60.0)
                self.titleNode.frame = CGRect(origin: CGPoint(x: left, y: 11.0), size: titleLayout.size)
                self.subtitleNode.frame = CGRect(origin: CGPoint(x: left, y: 15.0 + titleLayout.size.height), size: subtitleLayout.size)
                let pinSize = self.pinNode.image?.size ?? .zero
                self.pinNode.frame = CGRect(x: params.width - params.rightInset - pinSize.width - 12.0, y: height - pinSize.height - 12.0, width: pinSize.width, height: pinSize.height)
                self.separatorNode.backgroundColor = data.theme.chatList.itemSeparatorColor
                self.separatorNode.frame = CGRect(x: left, y: height - UIScreenPixel, width: max(0.0, params.width - left - params.rightInset), height: UIScreenPixel)
            })
        }
    }

    /// Original geometric cat artwork; no account photo, media or remote resource.
    private static func catAvatar(color: UIColor) -> UIImage {
        return UIGraphicsImageRenderer(size: CGSize(width: 60.0, height: 60.0)).image { renderer in
            let c = renderer.cgContext
            c.setFillColor(color.cgColor)
            c.fillEllipse(in: CGRect(x: 0, y: 0, width: 60, height: 60))
            c.setFillColor(UIColor.white.cgColor)
            c.move(to: CGPoint(x: 14, y: 35))
            c.addLine(to: CGPoint(x: 14, y: 16))
            c.addLine(to: CGPoint(x: 25, y: 23))
            c.addLine(to: CGPoint(x: 35, y: 23))
            c.addLine(to: CGPoint(x: 46, y: 16))
            c.addLine(to: CGPoint(x: 46, y: 35))
            c.addQuadCurve(to: CGPoint(x: 14, y: 35), control: CGPoint(x: 30, y: 56))
            c.fillPath()
            c.setFillColor(color.cgColor)
            c.fillEllipse(in: CGRect(x: 21, y: 31, width: 4, height: 4))
            c.fillEllipse(in: CGRect(x: 35, y: 31, width: 4, height: 4))
            c.move(to: CGPoint(x: 27, y: 38))
            c.addLine(to: CGPoint(x: 33, y: 38))
            c.addLine(to: CGPoint(x: 30, y: 41))
            c.closePath()
            c.fillPath()
        }
    }
}
