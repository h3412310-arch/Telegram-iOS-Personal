import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import TelegramUIPreferences
import AccountContext
import ItemListUI
import PresentationDataUtils
import AlertUI
import DeviceAccess
import SwiftUI
import ManualAITranslation
import ChatGPTTranslation
import BuildConfig

private final class XiaofeijiSettingsArguments {
    let action: (Int32) -> Void
    let transfer: (Int32, Bool) -> Void
    init(action: @escaping (Int32) -> Void, transfer: @escaping (Int32, Bool) -> Void) {
        self.action = action
        self.transfer = transfer
    }
}

private struct XiaofeijiSettingsEntry: ItemListNodeEntry {
    enum Kind: Equatable {
        case header(String)
        case text(String)
        case action(String)
        case check(String, Bool)
        case toggle(String, Bool)
    }
    let stableId: Int32
    let section: ItemListSectionId
    let kind: Kind

    static func < (lhs: Self, rhs: Self) -> Bool { return lhs.stableId < rhs.stableId }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! XiaofeijiSettingsArguments
        switch self.kind {
        case let .header(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .text(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .action(text):
            return ItemListDisclosureItem(presentationData: presentationData, title: text, label: "", sectionId: self.section, style: .blocks, action: {
                arguments.action(self.stableId)
            })
        case let .check(text, checked):
            return ItemListCheckboxItem(presentationData: presentationData, systemStyle: .glass, title: text, style: .left, checked: checked, zeroSeparatorInsets: false, sectionId: self.section, action: {
                arguments.action(self.stableId)
            })
        case let .toggle(text, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: text, value: value, sectionId: self.section, style: .blocks, updated: { arguments.transfer(self.stableId, $0) })
        }
    }
}

// UI lives in SettingsUI. TelegramCore owns only the existing Foundation transfer policy.
// Exact bundle + group gating excludes official builds and every extension.
public func xiaofeijiSettingsController(context: AccountContext) -> ViewController {
    let refresh = ValuePromise<Int>(0, ignoreRepeated: false)
    let arguments = XiaofeijiSettingsArguments(action: { id in
        guard HorizonTransferPolicy.isSupported else { return }
        switch id {
        case 12:
            Task { @MainActor in
                context.sharedContext.applicationBindings.presentNativeController(ChatGPTTranslationPresentation.diagnosticsController(additionalReport: horizonDiagnosticReport()))
            }
        case 31:
            // Local assistant authorization management; no translation form or automatic request.
            Task { @MainActor in
                let controller = UIHostingController(rootView: NavigationView {
                    AIAssistantSettingsView()
                })
                context.sharedContext.applicationBindings.presentNativeController(controller)
            }
        default:
            break
        }
    }, transfer: { id, value in
        guard HorizonTransferPolicy.isSupported else { return }
        let old = HorizonTransferPolicy.snapshot()
        if id == 1 { HorizonTransferPolicy.set(download: value ? .maximum : .none, uploadBoost: old.uploadBoost) }
        else if id == 4 { HorizonTransferPolicy.set(download: old.download, uploadBoost: value) }
        refresh.set(0)
    })

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, refresh.get())
    |> map { presentationData, _ -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let data = presentationData.withUpdated(theme: presentationData.theme.withModalBlocksBackground())
        var entries: [XiaofeijiSettingsEntry] = []
        func add(_ id: Int32, _ section: Int32, _ kind: XiaofeijiSettingsEntry.Kind) {
            entries.append(XiaofeijiSettingsEntry(stableId: id, section: section, kind: kind))
        }
        if HorizonTransferPolicy.isSupported {
            let transfer = HorizonTransferPolicy.snapshot()
            add(0, 0, .header("传输优化"))
            add(1, 0, .toggle("下载加速", transfer.download != .none))
            add(4, 0, .toggle("上传加速", transfer.uploadBoost))
            add(5, 0, .text("可能增加耗电。"))
            add(10, 1, .header("诊断"))
            add(12, 1, .action("诊断日志"))
            add(30, 3, .header("AI 助手"))
            add(31, 3, .action("授权文件与模型管理"))
            add(32, 3, .text("独立本机授权；不影响 Telegram 官方翻译，不自动读取聊天。"))
        }
        let state = ItemListControllerState(presentationData: ItemListPresentationData(data), title: .text("小飞机"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: data.strings.Common_Back))
        let list = ItemListNodeState(presentationData: ItemListPresentationData(data), entries: entries, style: .blocks, animateChanges: true)
        return (state, (list, arguments))
    }
    let controller = ItemListController(context: context, state: signal)
    return controller
}
