//
//  MessageDetailViewController.swift
//  Aftershock
//
//  Message reader matching the AfterShock Android app layout:
//  - ActionBar: `< [Icon] AREA_TAG` on left; Reply, Forward, Share, Overflow icons on right
//  - Compact 4-row header (`From :`, `To :`, `Subj :`, `Attr :`) with right-aligned dates
//  - Interrupted divider line with message counter (`── 1/9 ────────────────`)
//  - Full-height scrollable message body with horizontal swipe (ViewPager) between messages
//

import UIKit

final class MessageDetailViewController: UIViewController, UIPageViewControllerDataSource, UIPageViewControllerDelegate {

    private var messages: [StoredMessage]
    private var currentIndex: Int
    private var showKludges = false

    private var pageViewController: UIPageViewController!
    private var actionBarHeader: AfterShockActionBarHeader?

    private var currentMessage: StoredMessage {
        return messages[currentIndex]
    }

    init(messages: [StoredMessage], initialIndex: Int) {
        self.messages = messages
        self.currentIndex = max(0, min(initialIndex, max(0, messages.count - 1)))
        super.init(nibName: nil, bundle: nil)
    }

    convenience init(message: StoredMessage) {
        self.init(messages: [message], initialIndex: 0)
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = AfterShockTheme.screenBackground

        setupActionBar()
        setupPageViewController()
        markCurrentMessageRead()
    }

    // MARK: - Setup

    private func setupActionBar() {
        let areaTitle = messages.isEmpty ? "AfterShock" : currentMessage.areaTag
        actionBarHeader = AfterShockTheme.configureActionBar(for: self, title: areaTitle, showBack: true)

        let overflowItem = UIBarButtonItem(
            image: AfterShockIcons.overflowMenuIcon(),
            style: .plain,
            target: self,
            action: #selector(overflowTapped)
        )
        overflowItem.accessibilityLabel = NSLocalizedString("More options", comment: "")

        let shareItem = UIBarButtonItem(
            image: AfterShockIcons.shareIcon(),
            style: .plain,
            target: self,
            action: #selector(shareTapped)
        )
        shareItem.accessibilityLabel = NSLocalizedString("Share", comment: "")

        let forwardItem = UIBarButtonItem(
            image: AfterShockIcons.forwardIcon(),
            style: .plain,
            target: self,
            action: #selector(forwardMenuTapped)
        )
        forwardItem.accessibilityLabel = NSLocalizedString("Forward", comment: "")

        let replyItem = UIBarButtonItem(
            image: AfterShockIcons.replyIcon(),
            style: .plain,
            target: self,
            action: #selector(replyTapped)
        )
        replyItem.accessibilityLabel = NSLocalizedString("Reply", comment: "")

        // Visually left-to-right: Reply | Forward | Share | Overflow
        navigationItem.rightBarButtonItems = [overflowItem, shareItem, forwardItem, replyItem]
    }

    private func setupPageViewController() {
        pageViewController = UIPageViewController(
            transitionStyle: .scroll,
            navigationOrientation: .horizontal,
            options: [.interPageSpacing: 12]
        )
        pageViewController.dataSource = self
        pageViewController.delegate = self
        pageViewController.view.backgroundColor = AfterShockTheme.screenBackground
        pageViewController.view.translatesAutoresizingMaskIntoConstraints = false

        addChild(pageViewController)
        view.addSubview(pageViewController.view)

        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            pageViewController.view.topAnchor.constraint(equalTo: guide.topAnchor),
            pageViewController.view.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            pageViewController.view.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
            pageViewController.view.bottomAnchor.constraint(equalTo: guide.bottomAnchor)
        ])
        pageViewController.didMove(toParent: self)

        if let popGesture = navigationController?.interactivePopGestureRecognizer {
            for subview in pageViewController.view.subviews {
                if let scrollView = subview as? UIScrollView {
                    scrollView.panGestureRecognizer.require(toFail: popGesture)
                }
            }
        }

        if let initialPage = makePage(at: currentIndex) {
            pageViewController.setViewControllers([initialPage], direction: .forward, animated: false, completion: nil)
        }
    }

    private func makePage(at index: Int) -> MessageReaderPageViewController? {
        guard index >= 0 && index < messages.count else { return nil }
        return MessageReaderPageViewController(
            message: messages[index],
            index: index,
            totalCount: messages.count,
            showKludges: showKludges
        )
    }

    private func markCurrentMessageRead() {
        guard currentIndex >= 0 && currentIndex < messages.count else { return }
        let msg = messages[currentIndex]
        if !msg.isRead {
            MailStorage.shared.markMessageRead(id: msg.id, inArea: msg.areaTag)
            messages[currentIndex].isRead = true
        }
        actionBarHeader?.updateTitle(msg.areaTag)
    }

    private func refreshCurrentPage() {
        if let page = makePage(at: currentIndex) {
            pageViewController.setViewControllers([page], direction: .forward, animated: false, completion: nil)
        }
    }

    // MARK: - UIPageViewControllerDataSource & Delegate

    func pageViewController(
        _ pageViewController: UIPageViewController,
        viewControllerBefore viewController: UIViewController
    ) -> UIViewController? {
        guard let page = viewController as? MessageReaderPageViewController else { return nil }
        return makePage(at: page.pageIndex - 1)
    }

    func pageViewController(
        _ pageViewController: UIPageViewController,
        viewControllerAfter viewController: UIViewController
    ) -> UIViewController? {
        guard let page = viewController as? MessageReaderPageViewController else { return nil }
        return makePage(at: page.pageIndex + 1)
    }

    func pageViewController(
        _ pageViewController: UIPageViewController,
        didFinishAnimating finished: Bool,
        previousViewControllers: [UIViewController],
        transitionCompleted completed: Bool
    ) {
        guard completed,
              let visible = pageViewController.viewControllers?.first as? MessageReaderPageViewController else {
            return
        }
        currentIndex = visible.pageIndex
        markCurrentMessageRead()
    }

    // MARK: - Actions

    @objc private func replyTapped() {
        guard !messages.isEmpty else { return }
        openReply(inArea: currentMessage.areaTag)
    }

    @objc private func forwardMenuTapped() {
        guard !messages.isEmpty else { return }
        let msg = currentMessage

        let sheet = UIAlertController(
            title: NSLocalizedString("Reply Options", comment: ""),
            message: nil,
            preferredStyle: .actionSheet
        )
        sheet.addAction(UIAlertAction(
            title: NSLocalizedString("Forward", comment: ""),
            style: .default,
            handler: { [weak self] _ in
                self?.openForward()
            }
        ))
        if msg.areaTag != MailStorage.netmailTag {
            sheet.addAction(UIAlertAction(
                title: NSLocalizedString("Reply Privately via Netmail", comment: ""),
                style: .default,
                handler: { [weak self] _ in
                    self?.openReply(inArea: MailStorage.netmailTag)
                }
            ))
            sheet.addAction(UIAlertAction(
                title: String(format: NSLocalizedString("Reply in %@", comment: ""), msg.areaTag),
                style: .default,
                handler: { [weak self] _ in
                    self?.openReply(inArea: msg.areaTag)
                }
            ))
        }
        sheet.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel, handler: nil))

        if let popover = sheet.popoverPresentationController,
           let items = navigationItem.rightBarButtonItems, items.count > 2 {
            popover.barButtonItem = items[2]
        }
        present(sheet, animated: true, completion: nil)
    }

    @objc private func shareTapped() {
        guard !messages.isEmpty else { return }
        let msg = currentMessage
        let exportText = """
        Area : \(msg.areaTag)
        From : \(msg.fromName), \(msg.fromAddress)
        To   : \(msg.toName)
        Date : \(msg.dateString)
        Subj : \(msg.subject)

        \(msg.body)
        """
        let activity = UIActivityViewController(activityItems: [exportText], applicationActivities: nil)
        if let popover = activity.popoverPresentationController,
           let items = navigationItem.rightBarButtonItems, items.count > 1 {
            popover.barButtonItem = items[1]
        }
        present(activity, animated: true, completion: nil)
    }

    @objc private func overflowTapped() {
        guard !messages.isEmpty else { return }
        let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)

        let kludgeTitle = showKludges
            ? NSLocalizedString("Hide Kludges", comment: "")
            : NSLocalizedString("Show Kludges", comment: "")
        sheet.addAction(UIAlertAction(title: kludgeTitle, style: .default, handler: { [weak self] _ in
            guard let self = self else { return }
            self.showKludges.toggle()
            self.refreshCurrentPage()
        }))

        sheet.addAction(UIAlertAction(title: NSLocalizedString("Save Sender", comment: ""), style: .default, handler: { [weak self] _ in
            self?.saveSenderToAddressBook()
        }))

        sheet.addAction(UIAlertAction(title: NSLocalizedString("Delete", comment: ""), style: .destructive, handler: { [weak self] _ in
            self?.deleteCurrentMessage()
        }))

        sheet.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel, handler: nil))

        if let popover = sheet.popoverPresentationController {
            popover.barButtonItem = navigationItem.rightBarButtonItems?.first
        }
        present(sheet, animated: true, completion: nil)
    }

    private func openReply(inArea targetArea: String) {
        let composeVC = ComposeMessageViewController(areaTag: targetArea, replyTo: currentMessage)
        let nav = AfterShockNavigationController(rootViewController: composeVC)
        present(nav, animated: true, completion: nil)
    }

    private func openForward() {
        let composeVC = ComposeMessageViewController(areaTag: MailStorage.netmailTag, replyTo: nil, forwardMessage: currentMessage)
        let nav = AfterShockNavigationController(rootViewController: composeVC)
        present(nav, animated: true, completion: nil)
    }

    private func saveSenderToAddressBook() {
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
        let nav = AfterShockNavigationController(rootViewController: editor)
        present(nav, animated: true, completion: nil)
    }

    private func deleteCurrentMessage() {
        let msg = currentMessage
        MailStorage.shared.deleteMessage(id: msg.id, inArea: msg.areaTag)
        messages.remove(at: currentIndex)
        if messages.isEmpty {
            navigationController?.popViewController(animated: true)
            return
        }
        if currentIndex >= messages.count {
            currentIndex = messages.count - 1
        }
        markCurrentMessageRead()
        refreshCurrentPage()
    }
}

// MARK: - Single Message Page (Exact Match to AfterShock Android Screenshot 3)

private final class MessageReaderPageViewController: UIViewController {

    let pageIndex: Int
    private let message: StoredMessage
    private let totalCount: Int
    private let showKludges: Bool

    private let textView = UITextView()

    init(message: StoredMessage, index: Int, totalCount: Int, showKludges: Bool) {
        self.message = message
        self.pageIndex = index
        self.totalCount = totalCount
        self.showKludges = showKludges
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = AfterShockTheme.screenBackground
        setupLayout()
        renderBody()
    }

    private func setupLayout() {
        let headerStack = UIStackView()
        headerStack.axis = .vertical
        headerStack.spacing = 2
        headerStack.translatesAutoresizingMaskIntoConstraints = false

        let dateFormatted = AfterShockTheme.formatHeaderDate(message.date)
        let fromText = message.fromAddress.isEmpty ? message.fromName : "\(message.fromName), \(message.fromAddress)"
        let toText: String
        if message.areaTag == MailStorage.netmailTag && !message.toAddress.isEmpty {
            toText = "\(message.toName), \(message.toAddress)"
        } else {
            toText = message.toName
        }
        let attrText = AfterShockTheme.formatAttributes(message.attributesRaw)

        headerStack.addArrangedSubview(makeHeaderRow(
            label: NSLocalizedString("From", comment: ""),
            value: fromText,
            trailingDate: dateFormatted
        ))
        headerStack.addArrangedSubview(makeHeaderRow(
            label: NSLocalizedString("To", comment: ""),
            value: toText,
            trailingDate: nil
        ))
        headerStack.addArrangedSubview(makeHeaderRow(
            label: NSLocalizedString("Subj", comment: ""),
            value: message.subject,
            trailingDate: nil,
            allowWrap: true
        ))
        headerStack.addArrangedSubview(makeHeaderRow(
            label: NSLocalizedString("Attr", comment: ""),
            value: attrText,
            trailingDate: dateFormatted
        ))

        // Interrupted horizontal divider line: ── 1/9 ───────────────────
        let dividerContainer = UIView()
        dividerContainer.translatesAutoresizingMaskIntoConstraints = false

        let leftLine = UIView()
        leftLine.backgroundColor = AfterShockTheme.readerDivider
        leftLine.translatesAutoresizingMaskIntoConstraints = false

        let counterLabel = UILabel()
        counterLabel.text = "\(pageIndex + 1)/\(max(1, totalCount))"
        counterLabel.font = UIFont.systemFont(ofSize: 13, weight: .regular)
        counterLabel.textColor = AfterShockTheme.primaryText
        counterLabel.setContentHuggingPriority(.required, for: .horizontal)
        counterLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        counterLabel.translatesAutoresizingMaskIntoConstraints = false

        let rightLine = UIView()
        rightLine.backgroundColor = AfterShockTheme.readerDivider
        rightLine.translatesAutoresizingMaskIntoConstraints = false

        dividerContainer.addSubview(leftLine)
        dividerContainer.addSubview(counterLabel)
        dividerContainer.addSubview(rightLine)

        NSLayoutConstraint.activate([
            leftLine.leadingAnchor.constraint(equalTo: dividerContainer.leadingAnchor),
            leftLine.centerYAnchor.constraint(equalTo: counterLabel.centerYAnchor),
            leftLine.widthAnchor.constraint(equalToConstant: 12),
            leftLine.heightAnchor.constraint(equalToConstant: 1.0),

            counterLabel.topAnchor.constraint(equalTo: dividerContainer.topAnchor),
            counterLabel.bottomAnchor.constraint(equalTo: dividerContainer.bottomAnchor),
            counterLabel.leadingAnchor.constraint(equalTo: leftLine.trailingAnchor, constant: 5),

            rightLine.leadingAnchor.constraint(equalTo: counterLabel.trailingAnchor, constant: 5),
            rightLine.trailingAnchor.constraint(equalTo: dividerContainer.trailingAnchor),
            rightLine.centerYAnchor.constraint(equalTo: counterLabel.centerYAnchor),
            rightLine.heightAnchor.constraint(equalToConstant: 1.0)
        ])

        // Message body
        textView.backgroundColor = AfterShockTheme.screenBackground
        textView.textColor = AfterShockTheme.primaryText
        textView.isEditable = false
        textView.isSelectable = true
        textView.dataDetectorTypes = [.link]
        textView.textContainerInset = UIEdgeInsets(top: 6, left: 6, bottom: 16, right: 6)
        textView.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(headerStack)
        view.addSubview(dividerContainer)
        view.addSubview(textView)

        NSLayoutConstraint.activate([
            headerStack.topAnchor.constraint(equalTo: view.topAnchor, constant: 6),
            headerStack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8),
            headerStack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8),

            dividerContainer.topAnchor.constraint(equalTo: headerStack.bottomAnchor, constant: 2),
            dividerContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            dividerContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            textView.topAnchor.constraint(equalTo: dividerContainer.bottomAnchor, constant: 2),
            textView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            textView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            textView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    private func makeHeaderRow(
        label: String,
        value: String,
        trailingDate: String?,
        allowWrap: Bool = false
    ) -> UIView {
        let row = UIView()
        let headerFont = UIFont.systemFont(ofSize: 13.5, weight: .regular)

        let fieldLabel = UILabel()
        fieldLabel.text = label
        fieldLabel.font = headerFont
        fieldLabel.textColor = AfterShockTheme.primaryText
        fieldLabel.translatesAutoresizingMaskIntoConstraints = false

        let colonLabel = UILabel()
        colonLabel.text = ":"
        colonLabel.font = headerFont
        colonLabel.textColor = AfterShockTheme.primaryText
        colonLabel.setContentHuggingPriority(.required, for: .horizontal)
        colonLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        colonLabel.translatesAutoresizingMaskIntoConstraints = false

        let valueLabel = UILabel()
        valueLabel.text = value
        valueLabel.font = headerFont
        valueLabel.textColor = AfterShockTheme.primaryText
        valueLabel.numberOfLines = allowWrap ? 2 : 1
        valueLabel.lineBreakMode = .byTruncatingTail
        valueLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        valueLabel.translatesAutoresizingMaskIntoConstraints = false

        row.addSubview(fieldLabel)
        row.addSubview(colonLabel)
        row.addSubview(valueLabel)

        var constraints: [NSLayoutConstraint] = [
            fieldLabel.topAnchor.constraint(equalTo: row.topAnchor),
            fieldLabel.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            fieldLabel.widthAnchor.constraint(equalToConstant: 40),

            colonLabel.topAnchor.constraint(equalTo: row.topAnchor),
            colonLabel.leadingAnchor.constraint(equalTo: fieldLabel.trailingAnchor, constant: 2),

            valueLabel.topAnchor.constraint(equalTo: row.topAnchor),
            valueLabel.leadingAnchor.constraint(equalTo: colonLabel.trailingAnchor, constant: 5),
            valueLabel.bottomAnchor.constraint(equalTo: row.bottomAnchor)
        ]

        if let dateStr = trailingDate {
            let dateLabel = UILabel()
            dateLabel.text = dateStr
            dateLabel.font = headerFont
            dateLabel.textColor = AfterShockTheme.primaryText
            dateLabel.textAlignment = .right
            dateLabel.setContentHuggingPriority(.required, for: .horizontal)
            dateLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
            dateLabel.translatesAutoresizingMaskIntoConstraints = false

            row.addSubview(dateLabel)
            constraints.append(contentsOf: [
                dateLabel.topAnchor.constraint(equalTo: row.topAnchor),
                dateLabel.trailingAnchor.constraint(equalTo: row.trailingAnchor),
                valueLabel.trailingAnchor.constraint(lessThanOrEqualTo: dateLabel.leadingAnchor, constant: -8)
            ])
        } else {
            constraints.append(valueLabel.trailingAnchor.constraint(equalTo: row.trailingAnchor))
        }

        NSLayoutConstraint.activate(constraints)
        return row
    }

    private func renderBody() {
        let settings = GlobalSettings.instance.settings
        let fontSize = CGFloat(settings?.fontSize ?? SettingsHelper.DEFAULT_FONT_SIZE)
        let useFixedWidth = settings?.useFixedWidthFont ?? false
        let bodyFont: UIFont
        if useFixedWidth {
            bodyFont = UIFont(name: "Menlo-Regular", size: fontSize) ?? UIFont.systemFont(ofSize: fontSize)
        } else {
            bodyFont = UIFont.systemFont(ofSize: fontSize)
        }

        let attributed = NSMutableAttributedString()

        if showKludges && !message.kludges.isEmpty {
            let kludgeAttrs: [NSAttributedString.Key: Any] = [
                .font: bodyFont,
                .foregroundColor: AfterShockTheme.secondaryText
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
                color = AfterShockTheme.quoteText
            } else {
                color = AfterShockTheme.primaryText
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
}
