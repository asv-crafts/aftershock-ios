//
//  MessageListViewController.swift
//  Aftershock
//
//  Displays messages in a FidoNet Netmail or Echomail area in the AfterShock Android
//  Holo Light style, with chronological numbering (1..N) and automatic jump to unread.
//

import UIKit

final class MessageListViewController: UITableViewController {

    private let areaTag: String
    private var messages: [StoredMessage] = []
    private var didInitialScroll = false

    private var isNetmail: Bool {
        return areaTag.uppercased() == MailStorage.netmailTag
    }

    private var isSentNetmail: Bool {
        return areaTag.uppercased() == MailStorage.sentNetmailTag
    }

    private var isNetmailFolder: Bool {
        return isNetmail || isSentNetmail
    }

    init(areaTag: String) {
        self.areaTag = areaTag.uppercased()
        super.init(style: .plain)
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = AfterShockTheme.listBackground
        tableView.backgroundColor = AfterShockTheme.listBackground
        tableView.separatorColor = AfterShockTheme.rowSeparator
        tableView.separatorInset = .zero
        tableView.layoutMargins = .zero
        tableView.tableFooterView = UIView()
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 64
        tableView.register(MessageListCell.self, forCellReuseIdentifier: MessageListCell.reuseIdentifier)

        let displayTitle: String
        if isNetmail {
            displayTitle = NSLocalizedString("Netmail", comment: "")
        } else if isSentNetmail {
            displayTitle = NSLocalizedString("Sent Netmail", comment: "")
        } else {
            displayTitle = areaTag
        }
        AfterShockTheme.configureActionBar(for: self, title: displayTitle, showBack: true)

        let overflowItem = UIBarButtonItem(
            image: AfterShockIcons.overflowMenuIcon(),
            style: .plain,
            target: self,
            action: #selector(overflowTapped)
        )
        overflowItem.accessibilityLabel = NSLocalizedString("More options", comment: "")

        let composeItem = UIBarButtonItem(
            image: AfterShockIcons.composeIcon(),
            style: .plain,
            target: self,
            action: #selector(composeTapped)
        )
        composeItem.accessibilityLabel = NSLocalizedString("Compose", comment: "")

        if isNetmail {
            let sentItem = UIBarButtonItem(
                title: NSLocalizedString("Sent", comment: ""),
                style: .plain,
                target: self,
                action: #selector(openSentNetmailTapped)
            )
            sentItem.accessibilityLabel = NSLocalizedString("Sent Netmail", comment: "")
            navigationItem.rightBarButtonItems = [overflowItem, composeItem, sentItem]
        } else {
            navigationItem.rightBarButtonItems = [overflowItem, composeItem]
        }

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(reloadMessages),
            name: MailStorage.didUpdateNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(reloadMessages),
            name: GlobalSettings.settingsChangedNotification,
            object: nil
        )
        reloadMessages()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        reloadMessages()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if !didInitialScroll && !messages.isEmpty {
            didInitialScroll = true
            let targetIndex = messages.firstIndex(where: { !$0.isRead }) ?? (messages.count - 1)
            tableView.scrollToRow(at: IndexPath(row: targetIndex, section: 0), at: .middle, animated: false)
        }
    }

    @objc private func reloadMessages() {
        if !Thread.isMainThread {
            DispatchQueue.main.async { [weak self] in
                self?.reloadMessages()
            }
            return
        }
        messages = MailStorage.shared.getMessages(inArea: areaTag)
        tableView.reloadData()

        if messages.isEmpty {
            let label = UILabel()
            if isSentNetmail {
                label.text = NSLocalizedString("No sent Netmail messages yet.", comment: "")
            } else {
                label.text = NSLocalizedString("No messages in this area yet.\nTap Compose to write a message or poll your boss node.", comment: "")
            }
            label.numberOfLines = 0
            label.textAlignment = .center
            label.font = UIFont.systemFont(ofSize: 15)
            label.textColor = AfterShockTheme.secondaryText
            tableView.backgroundView = label
        } else {
            tableView.backgroundView = nil
        }
    }

    @objc private func openSentNetmailTapped() {
        let sentVC = MessageListViewController(areaTag: MailStorage.sentNetmailTag)
        navigationController?.pushViewController(sentVC, animated: true)
    }

    @objc private func composeTapped() {
        let targetArea = isSentNetmail ? MailStorage.netmailTag : areaTag
        let composeVC = ComposeMessageViewController(areaTag: targetArea, replyTo: nil)
        let nav = AfterShockNavigationController(rootViewController: composeVC)
        present(nav, animated: true, completion: nil)
    }

    @objc private func overflowTapped() {
        let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        if isNetmail {
            sheet.addAction(UIAlertAction(title: NSLocalizedString("Sent Netmail", comment: ""), style: .default, handler: { [weak self] _ in
                self?.openSentNetmailTapped()
            }))
        }
        sheet.addAction(UIAlertAction(title: NSLocalizedString("Read All", comment: ""), style: .default, handler: { [weak self] _ in
            guard let self = self else { return }
            MailStorage.shared.markAllRead(inArea: self.areaTag)
            self.reloadMessages()
        }))
        if !messages.isEmpty {
            sheet.addAction(UIAlertAction(title: NSLocalizedString("Go to Top", comment: ""), style: .default, handler: { [weak self] _ in
                self?.tableView.scrollToRow(at: IndexPath(row: 0, section: 0), at: .top, animated: true)
            }))
            sheet.addAction(UIAlertAction(title: NSLocalizedString("Go to Bottom", comment: ""), style: .default, handler: { [weak self] _ in
                guard let self = self, !self.messages.isEmpty else { return }
                self.tableView.scrollToRow(at: IndexPath(row: self.messages.count - 1, section: 0), at: .bottom, animated: true)
            }))
        }
        if isNetmailFolder {
            sheet.addAction(UIAlertAction(title: NSLocalizedString("Address Book", comment: ""), style: .default, handler: { [weak self] _ in
                let abVC = AddressBookViewController(mode: .manage)
                self?.navigationController?.pushViewController(abVC, animated: true)
            }))
        }
        sheet.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel, handler: nil))

        if let popover = sheet.popoverPresentationController {
            popover.barButtonItem = navigationItem.rightBarButtonItems?.first
        }
        present(sheet, animated: true, completion: nil)
    }

    // MARK: - UITableViewDataSource & Delegate

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return messages.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: MessageListCell.reuseIdentifier, for: indexPath) as! MessageListCell
        let msg = messages[indexPath.row]
        let fontSize = AfterShockTheme.configuredFontSize
        cell.configure(message: msg, number: indexPath.row + 1, baseFontSize: fontSize)
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let detailVC = MessageDetailViewController(messages: messages, initialIndex: indexPath.row)
        navigationController?.pushViewController(detailVC, animated: true)
    }

    override func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        if editingStyle == .delete {
            let msg = messages[indexPath.row]
            MailStorage.shared.deleteMessage(id: msg.id, inArea: areaTag)
            reloadMessages()
        }
    }
}

// MARK: - MessageListCell (Android AfterShock Adaptive Row)

private final class MessageListCell: UITableViewCell {

    static let reuseIdentifier = "MessageListCell"

    private let unreadDot = UIView()
    private let senderLabel = UILabel()
    private let dateLabel = UILabel()
    private let subjectLabel = UILabel()
    private let indexLabel = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)

        backgroundColor = AfterShockTheme.listBackground
        contentView.backgroundColor = AfterShockTheme.listBackground
        accessoryType = .none
        separatorInset = .zero
        layoutMargins = .zero

        let selectedBg = UIView()
        selectedBg.backgroundColor = AfterShockTheme.cellSelected
        selectedBackgroundView = selectedBg

        unreadDot.backgroundColor = AfterShockTheme.unreadDot
        unreadDot.layer.cornerRadius = 3.5
        unreadDot.translatesAutoresizingMaskIntoConstraints = false

        senderLabel.textColor = AfterShockTheme.primaryText
        senderLabel.numberOfLines = 1
        senderLabel.lineBreakMode = .byTruncatingTail
        senderLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        senderLabel.translatesAutoresizingMaskIntoConstraints = false

        dateLabel.textColor = AfterShockTheme.secondaryText
        dateLabel.textAlignment = .right
        dateLabel.numberOfLines = 1
        dateLabel.setContentHuggingPriority(.required, for: .horizontal)
        dateLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        dateLabel.translatesAutoresizingMaskIntoConstraints = false

        subjectLabel.textColor = AfterShockTheme.echoTagMaroon
        subjectLabel.numberOfLines = 1
        subjectLabel.lineBreakMode = .byTruncatingTail
        subjectLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        subjectLabel.translatesAutoresizingMaskIntoConstraints = false

        indexLabel.textColor = AfterShockTheme.secondaryText
        indexLabel.textAlignment = .right
        indexLabel.numberOfLines = 1
        indexLabel.setContentHuggingPriority(.required, for: .horizontal)
        indexLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        indexLabel.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(unreadDot)
        contentView.addSubview(senderLabel)
        contentView.addSubview(dateLabel)
        contentView.addSubview(subjectLabel)
        contentView.addSubview(indexLabel)

        NSLayoutConstraint.activate([
            unreadDot.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 10),
            unreadDot.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            unreadDot.widthAnchor.constraint(equalToConstant: 7),
            unreadDot.heightAnchor.constraint(equalToConstant: 7),

            senderLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 8),
            senderLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 24),

            dateLabel.centerYAnchor.constraint(equalTo: senderLabel.centerYAnchor),
            dateLabel.leadingAnchor.constraint(greaterThanOrEqualTo: senderLabel.trailingAnchor, constant: 8),
            dateLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),

            subjectLabel.topAnchor.constraint(equalTo: senderLabel.bottomAnchor, constant: 4),
            subjectLabel.leadingAnchor.constraint(equalTo: senderLabel.leadingAnchor),
            subjectLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -8),

            indexLabel.centerYAnchor.constraint(equalTo: subjectLabel.centerYAnchor),
            indexLabel.leadingAnchor.constraint(greaterThanOrEqualTo: subjectLabel.trailingAnchor, constant: 8),
            indexLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12)
        ])
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(message: StoredMessage, number: Int, baseFontSize: CGFloat) {
        let subjSize = max(13.0, min(20.0, baseFontSize + 1.0))
        let metaSize = max(11.5, min(16.0, baseFontSize - 1.0))

        unreadDot.isHidden = message.isRead

        let prefix: String
        if message.isOutbound {
            prefix = message.isSent
                ? NSLocalizedString("[Sent] ", comment: "")
                : NSLocalizedString("[Outbox] ", comment: "")
        } else {
            prefix = ""
        }

        let upperArea = message.areaTag.uppercased()
        let isNetmailFolder = upperArea == MailStorage.netmailTag || upperArea == MailStorage.sentNetmailTag
        let cleanFrom = isNetmailFolder ? PacketProcessor.stripParenthesizedNumbers(from: message.fromName) : message.fromName
        let cleanTo = isNetmailFolder ? PacketProcessor.stripParenthesizedNumbers(from: message.toName) : message.toName
        let cleanSubject = isNetmailFolder ? PacketProcessor.stripParenthesizedNumbers(from: message.subject) : message.subject

        senderLabel.text = "\(cleanFrom) → \(cleanTo)"
        senderLabel.font = message.isRead
            ? UIFont.systemFont(ofSize: metaSize, weight: .regular)
            : UIFont.systemFont(ofSize: metaSize, weight: .semibold)

        dateLabel.text = AfterShockTheme.formatHeaderDate(message.date)
        dateLabel.font = UIFont.systemFont(ofSize: max(11.0, metaSize - 1.0), weight: .regular)

        subjectLabel.text = "\(prefix)\(cleanSubject)"
        subjectLabel.font = message.isRead
            ? UIFont.systemFont(ofSize: subjSize, weight: .regular)
            : UIFont.systemFont(ofSize: subjSize, weight: .semibold)

        indexLabel.text = "#\(number)"
        indexLabel.font = UIFont.systemFont(ofSize: max(11.0, metaSize - 1.0), weight: .regular)
    }
}
