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
    private let initialRecipient: AddressBookEntry?

    private let toNameField = UITextField()
    private let toAddressField = UITextField()
    private let subjectField = UITextField()
    private let bodyTextView = UITextView()
    private let addressBookButton = UIButton(type: .system)

    private var isNetmail: Bool {
        return areaTag.uppercased() == MailStorage.netmailTag
    }

    init(areaTag: String, replyTo: StoredMessage?, initialRecipient: AddressBookEntry? = nil) {
        self.areaTag = areaTag.uppercased()
        self.replyTo = replyTo
        self.initialRecipient = initialRecipient
        super.init(nibName: nil, bundle: nil)
        self.title = replyTo == nil
            ? String(format: NSLocalizedString("New in %@", comment: ""), self.areaTag)
            : String(format: NSLocalizedString("Reply in %@", comment: ""), self.areaTag)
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

    private func setupLayout() {
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false

        // Row 1: To Name + Address Book picker button
        let toRow = UIStackView()
        toRow.axis = .horizontal
        toRow.spacing = 8
        toRow.alignment = .fill

        configureField(toNameField, placeholder: NSLocalizedString("To (Name)", comment: ""), keyboard: .default)

        addressBookButton.setTitle(NSLocalizedString("Address Book", comment: ""), for: .normal)
        addressBookButton.titleLabel?.font = UIFont.systemFont(ofSize: 14, weight: .medium)
        addressBookButton.contentEdgeInsets = UIEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)
        addressBookButton.layer.cornerRadius = 6
        addressBookButton.layer.borderWidth = 1.0
        addressBookButton.layer.borderColor = view.tintColor.cgColor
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
                keyboard: .numbersAndPunctuation
            )
            toAddressField.autocapitalizationType = .none
            toAddressField.autocorrectionType = .no
            stack.addArrangedSubview(toAddressField)
        }

        // Row 3: Subject
        configureField(subjectField, placeholder: NSLocalizedString("Subject", comment: ""), keyboard: .default)
        stack.addArrangedSubview(subjectField)

        // Message body editor with Done toolbar
        let fontSize = CGFloat(GlobalSettings.instance.settings?.fontSize ?? SettingsHelper.DEFAULT_FONT_SIZE)
        bodyTextView.font = UIFont(name: "Menlo-Regular", size: fontSize) ?? UIFont.systemFont(ofSize: fontSize)
        bodyTextView.layer.borderWidth = 1.0 / UIScreen.main.scale
        bodyTextView.layer.borderColor = UIColor.lightGray.cgColor
        bodyTextView.layer.cornerRadius = 6
        bodyTextView.textContainerInset = UIEdgeInsets(top: 8, left: 6, bottom: 8, right: 6)
        if #available(iOS 13.0, *) {
            bodyTextView.backgroundColor = .secondarySystemBackground
            bodyTextView.textColor = .label
        }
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
            stack.topAnchor.constraint(equalTo: guide.topAnchor, constant: 12),
            stack.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -14),

            bodyTextView.topAnchor.constraint(equalTo: stack.bottomAnchor, constant: 12),
            bodyTextView.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 14),
            bodyTextView.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -14),
            bodyTextView.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -12)
        ])
    }

    private func configureField(_ field: UITextField, placeholder: String, keyboard: UIKeyboardType) {
        field.placeholder = placeholder
        field.keyboardType = keyboard
        field.borderStyle = .roundedRect
        field.font = UIFont.systemFont(ofSize: 15)
        field.heightAnchor.constraint(equalToConstant: 36).isActive = true
    }

    private func prefillFields() {
        let settings = GlobalSettings.instance.settings

        if let original = replyTo {
            toNameField.text = original.fromName
            if isNetmail {
                toAddressField.text = original.fromAddress
            }
            if original.subject.lowercased().hasPrefix("re:") {
                subjectField.text = original.subject
            } else {
                subjectField.text = "Re: \(original.subject)"
            }

            var lines = [String]()
            if let replyHeader = settings?.replyHeader, !replyHeader.isEmpty {
                let expanded = replyHeader
                    .replacingOccurrences(of: "%from%", with: original.fromName)
                    .replacingOccurrences(of: "%to%", with: original.toName)
                    .replacingOccurrences(of: "%date%", with: original.dateString)
                lines.append(expanded)
            } else {
                lines.append(String(format: NSLocalizedString("Hello %@!", comment: ""), original.fromName))
            }
            lines.append("")

            let initials = extractInitials(from: original.fromName)
            for line in original.body.components(separatedBy: "\n") {
                if line.hasPrefix("---") || line.hasPrefix(" * Origin:") { break }
                if line.isEmpty { continue }
                lines.append(" \(initials)> \(line)")
            }
            lines.append("")
            if let sig = settings?.signature, !sig.isEmpty {
                lines.append(sig)
            }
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
                    toAddressField.text = settings?.uplinkFtnAddress.string4D ?? ""
                }
            }

            var lines = [String]()
            if let header = settings?.newMessageHeader, !header.isEmpty {
                let recipientName = toNameField.text ?? ""
                lines.append(header.replacingOccurrences(of: "%to%", with: recipientName))
                lines.append("")
            }
            if let sig = settings?.signature, !sig.isEmpty {
                lines.append("")
                lines.append(sig)
            }
            bodyTextView.text = lines.joined(separator: "\n")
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
        let nav = UINavigationController(rootViewController: picker)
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
