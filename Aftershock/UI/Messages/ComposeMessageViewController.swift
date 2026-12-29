//
//  ComposeMessageViewController.swift
//  Aftershock
//
//  Composes a Netmail or Echomail message (or reply), supports picking any FidoNet
//  node or point from the local Address Book, and packs an outbound Type 2+ .PKT.
//

import UIKit

final class ComposeMessageViewController: UIViewController {

    private let areaTag: String
    private let replyTo: StoredMessage?
    private let forwardMessage: StoredMessage?
    private let initialRecipient: AddressBookEntry?

    private let toNameField = UITextField()
    private let toAddressField = UITextField()
    private let subjectField = UITextField()
    private let bodyTextView = UITextView()
    private let addressBookButton = HoloButton(title: NSLocalizedString("Address Book", comment: ""))

    private var isNetmail: Bool {
        return areaTag.uppercased() == MailStorage.netmailTag
            || areaTag.uppercased() == MailStorage.sentNetmailTag
    }

    init(
        areaTag: String,
        replyTo: StoredMessage?,
        initialRecipient: AddressBookEntry? = nil,
        forwardMessage: StoredMessage? = nil
    ) {
        let upper = areaTag.uppercased()
        self.areaTag = (upper == MailStorage.sentNetmailTag) ? MailStorage.netmailTag : upper
        self.replyTo = replyTo
        self.initialRecipient = initialRecipient
        self.forwardMessage = forwardMessage
        super.init(nibName: nil, bundle: nil)
        let displayArea = (self.areaTag == MailStorage.netmailTag)
            ? NSLocalizedString("Netmail", comment: "")
            : self.areaTag
        if forwardMessage != nil {
            self.title = NSLocalizedString("Forward", comment: "")
        } else {
            self.title = replyTo == nil
                ? String(format: NSLocalizedString("New in %@", comment: ""), displayArea)
                : String(format: NSLocalizedString("Reply in %@", comment: ""), displayArea)
        }
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = AfterShockTheme.screenBackground

        navigationItem.leftBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .cancel,
            target: self,
            action: #selector(cancelTapped)
        )
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: NSLocalizedString("Send / Pack", comment: ""),
            style: .done,
            target: self,
            action: #selector(sendTapped)
        )

        setupLayout()
        prefillFields()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(keyboardWillShow(_:)),
            name: UIResponder.keyboardWillShowNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(keyboardWillHide(_:)),
            name: UIResponder.keyboardWillHideNotification,
            object: nil
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if #available(iOS 13.0, *) {
            if traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection) {
                applyDynamicBorderColors()
            }
        }
    }

    private func applyDynamicBorderColors() {
        let border = AfterShockTheme.fieldBorder.cgColor
        toNameField.layer.borderColor = border
        toAddressField.layer.borderColor = border
        subjectField.layer.borderColor = border
        bodyTextView.layer.borderColor = border
    }

    private func setupLayout() {
        let fontSize = AfterShockTheme.configuredFontSize
        let editorFont = AfterShockTheme.messageFont(size: fontSize)

        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false

        // Row 1: To Name + Address Book picker button
        let toRow = UIStackView()
        toRow.axis = .horizontal
        toRow.spacing = 8
        toRow.alignment = .fill

        configureField(
            toNameField,
            placeholder: NSLocalizedString("To (Name)", comment: ""),
            keyboard: .default,
            font: editorFont,
            fontSize: fontSize
        )

        let buttonFontSize = max(14.0, min(fontSize, 20.0))
        addressBookButton.titleLabel?.font = UIFont.systemFont(ofSize: buttonFontSize, weight: .regular)
        addressBookButton.titleLabel?.adjustsFontSizeToFitWidth = true
        addressBookButton.titleLabel?.minimumScaleFactor = 0.75
        addressBookButton.contentEdgeInsets = UIEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)
        addressBookButton.setContentHuggingPriority(.required, for: .horizontal)
        addressBookButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        addressBookButton.addTarget(self, action: #selector(openAddressBookTapped), for: .touchUpInside)

        toRow.addArrangedSubview(toNameField)
        toRow.addArrangedSubview(addressBookButton)
        stack.addArrangedSubview(toRow)

        // Row 2 (Netmail only): Destination FTN Address
        if isNetmail {
            configureField(
                toAddressField,
                placeholder: NSLocalizedString("Destination FTN Address (e.g. 2:292/854)", comment: ""),
                keyboard: .numbersAndPunctuation,
                font: editorFont,
                fontSize: fontSize
            )
            toAddressField.autocapitalizationType = .none
            toAddressField.autocorrectionType = .no
            stack.addArrangedSubview(toAddressField)
        }

        // Row 3: Subject
        configureField(
            subjectField,
            placeholder: NSLocalizedString("Subject", comment: ""),
            keyboard: .default,
            font: editorFont,
            fontSize: fontSize
        )
        stack.addArrangedSubview(subjectField)

        // Message body editor with Done toolbar
        bodyTextView.font = editorFont
        bodyTextView.backgroundColor = AfterShockTheme.fieldBackground
        bodyTextView.textColor = AfterShockTheme.primaryText
        bodyTextView.layer.borderWidth = 1.0
        bodyTextView.layer.borderColor = AfterShockTheme.fieldBorder.cgColor
        bodyTextView.layer.cornerRadius = 2.0
        bodyTextView.textContainerInset = UIEdgeInsets(top: 8, left: 6, bottom: 8, right: 6)
        bodyTextView.translatesAutoresizingMaskIntoConstraints = false

        let kbToolbar = UIToolbar()
        kbToolbar.sizeToFit()
        let abBarButton = UIBarButtonItem(
            title: NSLocalizedString("Address Book", comment: ""),
            style: .plain,
            target: self,
            action: #selector(openAddressBookTapped)
        )
        let flex = UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil)
        let done = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(dismissKeyboard))
        kbToolbar.items = [abBarButton, flex, done]
        bodyTextView.inputAccessoryView = kbToolbar
        toNameField.inputAccessoryView = kbToolbar
        toAddressField.inputAccessoryView = kbToolbar
        subjectField.inputAccessoryView = kbToolbar

        view.addSubview(stack)
        view.addSubview(bodyTextView)

        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: guide.topAnchor, constant: 10),
            stack.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -12),

            bodyTextView.topAnchor.constraint(equalTo: stack.bottomAnchor, constant: 10),
            bodyTextView.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 12),
            bodyTextView.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -12),
            bodyTextView.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -10)
        ])
    }

    private func configureField(
        _ field: UITextField,
        placeholder: String,
        keyboard: UIKeyboardType,
        font: UIFont,
        fontSize: CGFloat
    ) {
        field.attributedPlaceholder = NSAttributedString(
            string: placeholder,
            attributes: [.foregroundColor: AfterShockTheme.secondaryText, .font: font]
        )
        field.keyboardType = keyboard
        field.borderStyle = .none
        field.backgroundColor = AfterShockTheme.fieldBackground
        field.textColor = AfterShockTheme.primaryText
        field.layer.borderWidth = 1.0
        field.layer.borderColor = AfterShockTheme.fieldBorder.cgColor
        field.layer.cornerRadius = 2.0
        field.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 8, height: 1))
        field.leftViewMode = .always
        field.font = font
        let fieldHeight = max(36.0, ceil(fontSize * 1.65) + 12.0)
        field.heightAnchor.constraint(equalToConstant: fieldHeight).isActive = true
    }

    private func prefillFields() {
        let settings = GlobalSettings.instance.settings
        let raw = SettingsHelper.loadRawSettings()

        let uplinkAddr = settings?.uplinkFtnAddress.string4D
            ?? raw.uplinkFtnAddr.trimmingCharacters(in: .whitespacesAndNewlines)
        let newMessageHeader = settings?.newMessageHeader ?? raw.newMessageHeader
        let replyHeader = settings?.replyHeader ?? raw.replyHeader
        let signature = settings?.signature ?? raw.signature
        let tearlineSetting = settings?.tearline ?? raw.tearline
        let originSetting = settings?.origin ?? raw.origin
        let stationName = settings?.stationName ?? raw.stationName

        var primaryAddr = settings?.primaryAddress
        if primaryAddr == nil {
            let firstToken = raw.ftnAddrs
                .replacingOccurrences(of: ",", with: " ")
                .split(whereSeparator: { $0.isWhitespace })
                .first
            if let token = firstToken {
                primaryAddr = try? FTNAddress(address: String(token))
            }
        }

        let formattedTearline = PacketProcessor.formattedTearline(tearlineSetting: tearlineSetting)
        let formattedOrigin = PacketProcessor.formattedOriginLine(
            originSetting: originSetting,
            stationName: stationName,
            address: primaryAddr
        )

        var cursorOffset: Int?

        if let forwarded = forwardMessage {
            let cleanFromName = (forwarded.areaTag.uppercased() == MailStorage.netmailTag || forwarded.areaTag.uppercased() == MailStorage.sentNetmailTag)
                ? PacketProcessor.stripParenthesizedNumbers(from: forwarded.fromName)
                : forwarded.fromName
            let cleanToName = (forwarded.areaTag.uppercased() == MailStorage.netmailTag || forwarded.areaTag.uppercased() == MailStorage.sentNetmailTag)
                ? PacketProcessor.stripParenthesizedNumbers(from: forwarded.toName)
                : forwarded.toName
            let cleanSubject = (forwarded.areaTag.uppercased() == MailStorage.netmailTag || forwarded.areaTag.uppercased() == MailStorage.sentNetmailTag)
                ? PacketProcessor.stripParenthesizedNumbers(from: forwarded.subject)
                : forwarded.subject

            if let recipient = initialRecipient {
                toNameField.text = recipient.name
                if isNetmail {
                    toAddressField.text = recipient.displayAddress
                }
            } else {
                toNameField.text = isNetmail ? "Sysop" : "All"
                if isNetmail {
                    toAddressField.text = uplinkAddr
                }
            }
            if cleanSubject.lowercased().hasPrefix("fwd:") {
                subjectField.text = cleanSubject
            } else {
                subjectField.text = "Fwd: \(cleanSubject)"
            }

            var lines = [String]()
            lines.append("* Forwarded from area '\(forwarded.areaTag)'")
            lines.append("* Originally by: \(cleanFromName) (\(forwarded.fromAddress))")
            lines.append("* Originally to: \(cleanToName)")
            lines.append("* Original date: \(forwarded.dateString)")
            lines.append("")
            let rawForwardBody = (forwarded.areaTag.uppercased() == MailStorage.netmailTag && !forwarded.isOutbound)
                ? PacketProcessor.stripParenthesizedNumbersInBody(forwarded.body)
                : forwarded.body
            let neutralizedBody = rawForwardBody
                .components(separatedBy: "\n")
                .map { line -> String in
                    if line.hasPrefix("---") {
                        return "-+-" + String(line.dropFirst(3))
                    }
                    if line.hasPrefix(" * Origin:") {
                        return " + Origin:" + String(line.dropFirst(10))
                    }
                    return line
                }
                .joined(separator: "\n")
            lines.append(neutralizedBody)
            lines.append("")
            cursorOffset = (lines.joined(separator: "\n") as NSString).length
            if !signature.isEmpty {
                lines.append(signature)
            }
            lines.append(formattedTearline)
            lines.append(formattedOrigin)
            bodyTextView.text = lines.joined(separator: "\n")
        } else if let original = replyTo {
            let isOriginalNetmail = original.areaTag.uppercased() == MailStorage.netmailTag
                || original.areaTag.uppercased() == MailStorage.sentNetmailTag
            let cleanFromName = isOriginalNetmail
                ? PacketProcessor.stripParenthesizedNumbers(from: original.fromName)
                : original.fromName
            let cleanToName = isOriginalNetmail
                ? PacketProcessor.stripParenthesizedNumbers(from: original.toName)
                : original.toName
            let cleanSubject = isOriginalNetmail
                ? PacketProcessor.stripParenthesizedNumbers(from: original.subject)
                : original.subject

            toNameField.text = cleanFromName
            if isNetmail {
                toAddressField.text = original.fromAddress
            }
            if cleanSubject.lowercased().hasPrefix("re:") {
                subjectField.text = cleanSubject
            } else {
                subjectField.text = "Re: \(cleanSubject)"
            }

            var lines = [String]()
            if !replyHeader.isEmpty {
                let expanded = replyHeader
                    .replacingOccurrences(of: "%from%", with: cleanFromName)
                    .replacingOccurrences(of: "%to%", with: cleanToName)
                    .replacingOccurrences(of: "%date%", with: original.dateString)
                lines.append(expanded)
            } else {
                lines.append(String(format: NSLocalizedString("Hello %@!", comment: ""), cleanFromName))
            }
            lines.append("")

            let originalBody = (isOriginalNetmail && !original.isOutbound)
                ? PacketProcessor.stripParenthesizedNumbersInBody(original.body)
                : original.body
            let initials = extractInitials(from: cleanFromName)
            for line in originalBody.components(separatedBy: "\n") {
                if line.hasPrefix("---") || line.hasPrefix(" * Origin:") { break }
                if line.isEmpty { continue }
                lines.append(" \(initials)> \(line)")
            }
            lines.append("")
            cursorOffset = (lines.joined(separator: "\n") as NSString).length
            lines.append("")
            if !signature.isEmpty {
                lines.append(signature)
            }
            lines.append(formattedTearline)
            lines.append(formattedOrigin)
            bodyTextView.text = lines.joined(separator: "\n")
        } else {
            if let recipient = initialRecipient {
                toNameField.text = recipient.name
                if isNetmail {
                    toAddressField.text = recipient.displayAddress
                }
            } else {
                toNameField.text = isNetmail ? "Sysop" : "All"
                if isNetmail {
                    toAddressField.text = uplinkAddr
                }
            }

            var lines = [String]()
            if !newMessageHeader.isEmpty {
                let recipientName = toNameField.text ?? ""
                lines.append(newMessageHeader.replacingOccurrences(of: "%to%", with: recipientName))
                lines.append("")
                cursorOffset = (lines.joined(separator: "\n") as NSString).length
            } else {
                cursorOffset = 0
            }
            lines.append("")
            if !signature.isEmpty {
                lines.append(signature)
            }
            lines.append(formattedTearline)
            lines.append(formattedOrigin)
            bodyTextView.text = lines.joined(separator: "\n")
        }

        if let offset = cursorOffset {
            let maxLen = (bodyTextView.text as NSString).length
            bodyTextView.selectedRange = NSRange(location: min(offset, maxLen), length: 0)
        }
    }

    private func extractInitials(from name: String) -> String {
        let parts = name.split(whereSeparator: { $0.isWhitespace })
        let chars = parts.compactMap { $0.first }
        return chars.isEmpty ? "F" : String(chars.prefix(2))
    }

    // MARK: - Actions

    @objc private func openAddressBookTapped() {
        view.endEditing(true)
        let picker = AddressBookViewController(mode: .select(onSelect: { [weak self] entry in
            guard let self = self else { return }
            self.toNameField.text = entry.name
            if self.isNetmail {
                self.toAddressField.text = entry.displayAddress
            }
        }))
        let nav = AfterShockNavigationController(rootViewController: picker)
        present(nav, animated: true, completion: nil)
    }

    @objc private func dismissKeyboard() {
        view.endEditing(true)
    }

    @objc private func cancelTapped() {
        dismiss(animated: true, completion: nil)
    }

    @objc private func keyboardWillShow(_ notification: Notification) {
        guard let frame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
        let bottomInset = max(0, frame.height - view.safeAreaInsets.bottom)
        bodyTextView.contentInset.bottom = bottomInset
        bodyTextView.scrollIndicatorInsets.bottom = bottomInset
    }

    @objc private func keyboardWillHide(_ notification: Notification) {
        bodyTextView.contentInset.bottom = 0
        bodyTextView.scrollIndicatorInsets.bottom = 0
    }

    @objc private func sendTapped() {
        view.endEditing(true)

        let settings: InstanceSettings
        if let cached = GlobalSettings.instance.settings {
            settings = cached
        } else {
            do {
                try SettingsHelper.retrieveSettings()
                guard let loaded = GlobalSettings.instance.settings else {
                    showError(NSLocalizedString("Please configure your FidoNet settings first.", comment: ""))
                    return
                }
                settings = loaded
            } catch let err as SettingsHelper.SettingsError {
                showError(SettingsHelper.getErrorMessage(error: err))
                return
            } catch {
                showError(error.localizedDescription)
                return
            }
        }

        let toName = (toNameField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !toName.isEmpty else {
            showError(NSLocalizedString("Recipient name cannot be empty.", comment: ""))
            return
        }

        var destAddr: FTNAddress?
        if isNetmail {
            let addrText = (toAddressField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            do {
                destAddr = try FTNAddress(address: addrText)
            } catch {
                showError(NSLocalizedString("Invalid destination FTN address.", comment: ""))
                return
            }
        }

        let subject = (subjectField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !subject.isEmpty else {
            showError(NSLocalizedString("Subject cannot be empty.", comment: ""))
            return
        }

        let body = bodyTextView.text ?? ""
        let processor = PacketProcessor(storage: .shared)

        do {
            let packed = try processor.composeAndPackMessage(
                areaTag: areaTag,
                toName: toName,
                destAddress: destAddr,
                subject: subject,
                body: body,
                replyToMsgId: replyTo?.msgId,
                settings: settings
            )
            let alert = UIAlertController(
                title: NSLocalizedString("Packet Created", comment: ""),
                message: String(
                    format: NSLocalizedString("Saved outbound packet %@. Poll your boss node now to transmit it?", comment: ""),
                    packed.packetURL.lastPathComponent
                ),
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: NSLocalizedString("Later", comment: ""), style: .cancel, handler: { [weak self] _ in
                self?.dismiss(animated: true, completion: nil)
            }))
            alert.addAction(UIAlertAction(title: NSLocalizedString("Poll Now", comment: ""), style: .default, handler: { [weak self] _ in
                self?.dismiss(animated: true) {
                    PollManager.shared.startPoll()
                }
            }))
            present(alert, animated: true, completion: nil)
        } catch {
            showError(error.localizedDescription)
        }
    }

    private func showError(_ message: String) {
        let alert = UIAlertController(title: NSLocalizedString("Cannot Pack Message", comment: ""), message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default, handler: nil))
        present(alert, animated: true, completion: nil)
    }
}
