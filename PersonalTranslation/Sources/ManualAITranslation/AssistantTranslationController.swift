#if os(iOS)
import UIKit

// Optional, explicit external translation. Never invoked by the official Translate action,
// official API failure, chat streaming, model output, or a background subscription.
@MainActor public enum AssistantTranslationPresentation {
    public static func controller(for selection: TranslationSelection) -> UIViewController? {
        guard (try? selection.validate()) != nil else { return nil }
        let content = AssistantTranslationController(selection: selection)
        let navigation = UINavigationController(rootViewController: content)
        navigation.modalPresentationStyle = .pageSheet
        navigation.sheetPresentationController?.detents = [.medium(), .large()]
        navigation.sheetPresentationController?.prefersGrabberVisible = true
        return navigation
    }
}

@MainActor private final class AssistantTranslationController: UIViewController {
    private let selection: TranslationSelection
    private let source = UITextView()
    private let result = UITextView()
    private let service = UILabel()
    private let targetButton = UIButton(type: .system)
    private let translate = UIButton(type: .system)
    private let store = ImportedProviderStore()
    private var target = "简体中文"
    private var requestTask: Task<Void, Never>?
    private var backgroundObserver: NSObjectProtocol?
    init(selection: TranslationSelection) { self.selection = selection; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    deinit {
        requestTask?.cancel()
        if let backgroundObserver { NotificationCenter.default.removeObserver(backgroundObserver) }
    }
    override func viewDidLoad() {
        super.viewDidLoad(); title = "AI 翻译 · 外部服务"
        view.backgroundColor = .systemBackground
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "关闭", style: .done, target: self, action: #selector(close))
        for text in [source, result] {
            text.isEditable = false; text.font = .preferredFont(forTextStyle: .body)
            text.backgroundColor = .secondarySystemBackground; text.layer.cornerRadius = 12
        }
        source.text = selection.text; source.accessibilityLabel = "本次选择的原文"
        result.text = "尚未外发。此操作独立于 Telegram 官方翻译，不会加入助手聊天上下文。"
        service.font = .preferredFont(forTextStyle: .caption1); service.numberOfLines = 0
        targetButton.setTitle("目标语言：" + target, for: .normal)
        targetButton.addTarget(self, action: #selector(chooseTarget), for: .touchUpInside)
        translate.setTitle("同意本次外发并翻译…", for: .normal)
        translate.addTarget(self, action: #selector(confirm), for: .touchUpInside)
        let stack = UIStackView(arrangedSubviews: [service, targetButton, source, translate, result]); stack.axis = .vertical; stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16), stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            source.heightAnchor.constraint(equalTo: result.heightAnchor)
        ])
        refresh()
        backgroundObserver = NotificationCenter.default.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.cancel(); self?.presentedViewController?.dismiss(animated: false) }
        }
    }
    override func viewWillDisappear(_ animated: Bool) { super.viewWillDisappear(animated); cancel() }
    private var provider: ImportedProvider? {
        let id = UserDefaults.standard.string(forKey: "personalAI.importedSelection") ?? ""
        return store.providers.first { $0.id == id }
    }
    private func refresh() {
        store.reload()
        if let p = provider, !p.selectedModel.isEmpty {
            service.text = "服务：\(p.name) · \(URL(string: p.endpoint)?.host ?? "")\n模型：\(p.selectedModel)\n仅本条原文 \(selection.text.utf8.count) UTF-8字节；API可能计费/Codex消耗计划额度。"
            translate.isEnabled = true
        } else {
            service.text = "未选择模型。请到小飞机 → AI助手 → 授权，在唯一供应商管理入口导入并选择。"
            translate.isEnabled = false
        }
    }
    @objc private func chooseTarget() {
        guard requestTask == nil else { return }
        let alert = UIAlertController(title: "目标语言", message: nil, preferredStyle: .actionSheet)
        for language in ["简体中文", "繁體中文", "English", "日本語", "한국어", "Español", "Français", "Deutsch", "Русский", "العربية"] {
            alert.addAction(UIAlertAction(title: language, style: .default) { [weak self] _ in
                self?.target = language; self?.targetButton.setTitle("目标语言：" + language, for: .normal)
            })
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.popoverPresentationController?.sourceView = targetButton
        alert.popoverPresentationController?.sourceRect = targetButton.bounds
        present(alert, animated: true)
    }
    @objc private func confirm() {
        if requestTask != nil { cancel(); return }
        refresh()
        guard let p = provider, !p.selectedModel.isEmpty, (try? selection.validate()) != nil else { return }
        let language = target
        let alert = UIAlertController(title: "仅本次 AI 翻译？", message: (service.text ?? "") + "\n目标：\(language)\n不会发送其他消息、身份或日志；不会重试、切换或调用官方翻译。", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "同意并发送", style: .default) { [weak self] _ in
            guard let self, self.requestTask == nil, UIApplication.shared.applicationState == .active else { return }
            self.result.text = "翻译中…"; self.translate.setTitle("停止", for: .normal); self.targetButton.isEnabled = false
            self.requestTask = Task { [weak self, selection = self.selection] in
                do {
                    let text = try await CodexImportedClient.shared.translate(p, selection: selection, target: language, confirmed: true)
                    try Task.checkCancellation(); self?.result.text = text
                } catch {
                    guard !Task.isCancelled else { return }
                    self?.result.text = AssistantChatService.safeFailure(error)
                }
                self?.requestTask = nil; self?.translate.setTitle("同意本次外发并翻译…", for: .normal); self?.targetButton.isEnabled = true
            }
        })
        present(alert, animated: true)
    }
    private func cancel() {
        guard requestTask != nil else { return }
        requestTask?.cancel(); requestTask = nil; result.text = "已停止；未自动重试。"
        translate.setTitle("同意本次外发并翻译…", for: .normal); targetButton.isEnabled = true
    }
    @objc private func close() { cancel(); dismiss(animated: true) }
}
#endif
