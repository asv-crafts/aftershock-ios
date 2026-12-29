//
//  MessageDetailViewController.swift
//  Aftershock
//
//  Renders a FidoNet message with headers, quote/tearline syntax coloring, prev/next
//  message navigation, kludge toggle, Reply / Netmail Reply, and Save Sender to Address Book.
//

import UIKit

final class MessageDetailViewController: UIViewController {

    private var messages: [StoredMessage]
    private var currentIndex: Int
    private var showKludges = false

    private let headerLabel = UILabel()
    private let textView = UITextView()
    private let bottomToolbar = UIToolbar()
    private var prevButton: UIBarButtonItem!
    private var nextButton: UIBarButtonItem!

    private var currentMessage: StoredMessage {
        return messages[currentIndex]
    }

    init(messages: [StoredMessage], initialIndex: Int) {
        self.messages = messages
        self.currentIndex = max(0, min(initialIndex, max(0, messages.count - 1)))
        super.init(nibName: nil, bundle: nil)
        self.title = currentMessage.areaTag
    }

    convenience init(message: StoredMessage) {
        self.init(messages: [message], initialIndex: 0)
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        if #available(iOS 13.0, *) {
            view.backgroundColor = .systemBackground
        } else {
            view.backgroundColor = .white
        }

        let replyItem = UIBarButtonItem(
            barButtonSystemItem: .reply,
            target: self,
            action: #selector(replyMenuTapped)
        )
        let kludgeItem = UIBarButtonItem(
            title: NSLocalizedString("Kludges", comment: ""),
            style: .plain,
            target: self,
            action: #selector(toggleKludgesTapped)
        )
        navigationItem.rightBarButtonItems = [replyItem, kludgeItem]

        setupViews()
        setupBottomToolbar()
        markCurrentReadAndRender()
    }

    private func setupViews() {
        headerLabel.numberOfLines = 0
        headerLabel.font = UIFont.systemFont(ofSize: 13)
        if #available(iOS 13.0, *) {
            headerLabel.backgroundColor = .secondarySystemBackground
            headerLabel.textColor = .label
        } else {
            headerLabel.backgroundColor = UIColor(white: 0.95, alpha: 1.0)
            headerLabel.textColor = .black
        }
        headerLabel.translatesAutoresizingMaskIntoConstraints = false

        let headerContainer = UIView()
        headerContainer.backgroundColor = headerLabel.backgroundColor
        headerContainer.translatesAutoresizingMaskIntoConstraints = false
        headerContainer.addSubview(headerLabel)

        let divider = UIView()
        divider.backgroundColor = UIColor(white: 0.8, alpha: 1.0)
        divider.translatesAutoresizingMaskIntoConstraints = false

        textView.isEditable = false
        textView.isSelectable = true
        textView.dataDetectorTypes = [.link]
        textView.textContainerInset = UIEdgeInsets(top: 12, left: 12, bottom: 16, right: 12)
        if #available(iOS 13.0, *) {
            textView.backgroundColor = .systemBackground
            textView.textColor = .label
        }
        textView.translatesAutoresizingMaskIntoConstraints = false

        bottomToolbar.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(headerContainer)
        view.addSubview(divider)
        view.addSubview(textView)
        view.addSubview(bottomToolbar)

        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            headerContainer.topAnchor.constraint(equalTo: guide.topAnchor),
            headerContainer.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            headerContainer.trailingAnchor.constraint(equalTo: guide.trailingAnchor),

            headerLabel.topAnchor.constraint(equalTo: headerContainer.topAnchor, constant: 10),
            headerLabel.leadingAnchor.constraint(equalTo: headerContainer.leadingAnchor, constant: 14),
            headerLabel.trailingAnchor.constraint(equalTo: headerContainer.trailingAnchor, constant: -14),
            headerLabel.bottomAnchor.constraint(equalTo: headerContainer.bottomAnchor, constant: -10),

            divider.topAnchor.constraint(equalTo: headerContainer.bottomAnchor),
            divider.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            divider.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
            divider.heightAnchor.constraint(equalToConstant: 1.0 / UIScreen.main.scale),

            textView.topAnchor.constraint(equalTo: divider.bottomAnchor),
            textView.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            textView.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
            textView.bottomAnchor.constraint(equalTo: bottomToolbar.topAnchor),

            bottomToolbar.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            bottomToolbar.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
            bottomToolbar.bottomAnchor.constraint(equalTo: guide.bottomAnchor)
        ])
    }

    private func setupBottomToolbar() {
        prevButton = UIBarButtonItem(
            title: NSLocalizedString("Previous", comment: ""),
            style: .plain,
            target: self,
            action: #selector(previousTapped)
        )
        nextButton = UIBarButtonItem(
            title: NSLocalizedString("Next", comment: ""),
            style: .plain,
            target: self,
            action: #selector(nextTapped)
        )
        let saveContactButton = UIBarButtonItem(
            title: NSLocalizedString("Save Sender", comment: ""),
            style: .plain,
            target: self,
            action: #selector(saveSenderToAddressBookTapped)
        )
        let flex1 = UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil)
        let flex2 = UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil)
        bottomToolbar.items = [prevButton, flex1, saveContactButton, flex2, nextButton]
    }

    private func markCurrentReadAndRender() {
        let msg = currentMessage
        if !msg.isRead {
            MailStorage.shared.markMessageRead(id: msg.id, inArea: msg.areaTag)
            messages[currentIndex].isRead = true
        }
        renderContent()
    }

    private func renderContent() {
        let message = currentMessage
        if messages.count > 1 {
            title = "\(message.areaTag) (\(currentIndex + 1)/\(messages.count))"
        } else {
            title = message.areaTag
        }

        prevButton.isEnabled = currentIndex > 0
        nextButton.isEnabled = currentIndex < messages.count - 1

        let fromPrefix = NSLocalizedString("From:", comment: "")
        let toPrefix = NSLocalizedString("To:", comment: "")
        let datePrefix = NSLocalizedString("Date:", comment: "")
        let subjPrefix = NSLocalizedString("Subj:", comment: "")
        let toAddrSuffix = message.areaTag == MailStorage.netmailTag ? " (\(message.toAddress))" : ""

        headerLabel.text = """
        \(fromPrefix) \(message.fromName) (\(message.fromAddress))
        \(toPrefix) \(message.toName)\(toAddrSuffix)
        \(datePrefix) \(message.dateString)
        \(subjPrefix) \(message.subject)
        """

        let fontSize = CGFloat(GlobalSettings.instance.settings?.fontSize ?? SettingsHelper.DEFAULT_FONT_SIZE)
        let bodyFont = UIFont(name: "Menlo-Regular", size: fontSize) ?? UIFont.systemFont(ofSize: fontSize)

        let baseColor: UIColor
        let quoteColor: UIColor
        let metaColor: UIColor
        if #available(iOS 13.0, *) {
            baseColor = .label
            quoteColor = .systemTeal
            metaColor = .secondaryLabel
        } else {
            baseColor = .black
            quoteColor = UIColor(red: 0.0, green: 0.45, blue: 0.55, alpha: 1.0)
            metaColor = .gray
        }

        let attributed = NSMutableAttributedString()

        if showKludges && !message.kludges.isEmpty {
            let kludgeAttrs: [NSAttributedString.Key: Any] = [
                .font: bodyFont,
                .foregroundColor: metaColor
            ]
            for k in message.kludges {
                attributed.append(NSAttributedString(string: "@\(k)\n", attributes: kludgeAttrs))
            }
            attributed.append(NSAttributedString(string: "\n", attributes: kludgeAttrs))
        }

        let lines = message.body.components(separatedBy: "\n")
        for (idx, line) in lines.enumerated() {
            let suffix = idx == lines.count - 1 ? "" : "\n"
            let color: UIColor
            if isQuoteLine(line) {
                color = quoteColor
            } else if line.hasPrefix("---") || line.hasPrefix(" * Origin:") {
                color = metaColor
            } else {
                color = baseColor
            }
            attributed.append(NSAttributedString(
                string: line + suffix,
                attributes: [.font: bodyFont, .foregroundColor: color]
            ))
        }

        textView.attributedText = attributed
        textView.setContentOffset(.zero, animated: false)
    }

    private func isQuoteLine(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard let gtIndex = trimmed.firstIndex(of: ">") else { return false }
        let prefixLen = trimmed.distance(from: trimmed.startIndex, to: gtIndex)
        return prefixLen <= 5
    }

    // MARK: - Actions

    @objc private func previousTapped() {
        guard currentIndex > 0 else { return }
        currentIndex -= 1
        markCurrentReadAndRender()
    }

    @objc private func nextTapped() {
        guard currentIndex < messages.count - 1 else { return }
        currentIndex += 1
        markCurrentReadAndRender()
    }

    @objc private func toggleKludgesTapped() {
        showKludges.toggle()
        renderContent()
    }

    @objc private func saveSenderToAddressBookTapped() {
        let msg = currentMessage
        let editor = AddressBookEntryEditorViewController(
            entry: nil,
            prefillName: msg.fromName,
            prefillAddress: msg.fromAddress
        ) { [weak self] saved in
            let alert = UIAlertController(
                title: NSLocalizedString("Saved to Address Book", comment: ""),
                message: "\(saved.name) (\(saved.displayAddress))",
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default, handler: nil))
            self?.present(alert, animated: true, completion: nil)
        }
        let nav = UINavigationController(rootViewController: editor)
        present(nav, animated: true, completion: nil)
    }

    @objc private func replyMenuTapped() {
        let msg = currentMessage
        if msg.areaTag == MailStorage.netmailTag {
            openReply(inArea: MailStorage.netmailTag)
            return
        }

        let sheet = UIAlertController(
            title: NSLocalizedString("Reply Options", comment: ""),
            message: nil,
            preferredStyle: .actionSheet
        )
        sheet.addAction(UIAlertAction(
            title: String(format: NSLocalizedString("Reply in %@", comment: ""), msg.areaTag),
            style: .default,
            handler: { [weak self] _ in
                self?.openReply(inArea: msg.areaTag)
            }
        ))
        sheet.addAction(UIAlertAction(
            title: NSLocalizedString("Reply Privately via Netmail", comment: ""),
            style: .default,
            handler: { [weak self] _ in
                self?.openReply(inArea: MailStorage.netmailTag)
            }
        ))
        sheet.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel, handler: nil))

        if let popover = sheet.popoverPresentationController {
            popover.barButtonItem = navigationItem.rightBarButtonItems?.first
        }
        present(sheet, animated: true, completion: nil)
    }

    private func openReply(inArea targetArea: String) {
        let composeVC = ComposeMessageViewController(areaTag: targetArea, replyTo: currentMessage)
        let nav = UINavigationController(rootViewController: composeVC)
        present(nav, animated: true, completion: nil)
    }
}
