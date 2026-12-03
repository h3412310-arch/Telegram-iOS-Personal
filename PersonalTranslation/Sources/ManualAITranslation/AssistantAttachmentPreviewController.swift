#if os(iOS)
import UIKit

/// Local, scrollable exact-text preview; never opens the source file or a network URL.
@MainActor
final class AssistantAttachmentPreviewController: UIViewController {
    private let heading: String
    private let body: String
    private let approvalTitle: String?
    private let approved: (() -> Void)?
    private let closed: () -> Void
    init(title: String, text: String, approvalTitle: String? = nil, approved: (() -> Void)? = nil, closed: @escaping () -> Void) {
        heading = title; body = text; self.approvalTitle = approvalTitle; self.approved = approved; self.closed = closed
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor.black.withAlphaComponent(0.35)
        let panel = UIStackView(); panel.axis = .vertical; panel.spacing = 12
        panel.isLayoutMarginsRelativeArrangement = true
        panel.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16)
        panel.backgroundColor = .systemBackground; panel.layer.cornerRadius = 16
        let title = UILabel(); title.text = heading; title.numberOfLines = 0; title.font = .preferredFont(forTextStyle: .headline)
        let text = UITextView(); text.isEditable = false; text.isSelectable = true
        text.font = .preferredFont(forTextStyle: .body); text.text = body
        text.accessibilityIdentifier = "assistant.attachments.exactPreview"
        let cancel = UIButton(type: .system); cancel.setTitle("关闭 / 不发送", for: .normal)
        cancel.addTarget(self, action: #selector(closePressed), for: .touchUpInside)
        panel.addArrangedSubview(title); panel.addArrangedSubview(text); panel.addArrangedSubview(cancel)
        if let approvalTitle {
            let button = UIButton(type: .system); button.setTitle(approvalTitle, for: .normal)
            button.accessibilityIdentifier = "assistant.attachments.approveSend"
            button.addTarget(self, action: #selector(approvePressed), for: .touchUpInside)
            panel.addArrangedSubview(button)
        }
        panel.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(panel)
        NSLayoutConstraint.activate([
            panel.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 12),
            panel.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -12),
            panel.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12),
            panel.heightAnchor.constraint(equalTo: view.safeAreaLayoutGuide.heightAnchor, multiplier: 0.72)
        ])
    }
    @objc private func closePressed() { closed() }
    @objc private func approvePressed() { approved?() }
}
#endif
