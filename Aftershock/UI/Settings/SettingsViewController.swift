//
//  SettingsViewController.swift
//  Aftershock
//
//  In-app configuration screen for FidoNet node address, boss node address,
//  binkd/Binkp parameters, message composing templates, and storage settings.
//

import UIKit

final class SettingsViewController: UITableViewController {

    private enum Section: Int, CaseIterable {
        case fidoNetwork
        case identity
        case binkdOptions
        case composing
        case appearanceAndStorage
        case actions

        var title: String? {
            switch self {
            case .fidoNetwork:
                return NSLocalizedString("FidoNet Node & Boss Node", comment: "")
            case .identity:
                return NSLocalizedString("Personal & Station Settings", comment: "")
            case .binkdOptions:
                return NSLocalizedString("Binkd / Polling Settings", comment: "")
            case .composing:
                return NSLocalizedString("Messages Composing", comment: "")
            case .appearanceAndStorage:
                return NSLocalizedString("Appearance & Data Storage", comment: "")
            case .actions:
                return nil
            }
        }

        var footer: String? {
            switch self {
            case .fidoNetwork:
                return NSLocalizedString("Enter your FidoNet node/point address (space-separated for AKAs, e.g. 2:292/854.1) and your boss/uplink node number (e.g. 2:292/854). Leave Packet Password empty to reuse the Boss Session Password.", comment: "")
            case .binkdOptions:
                return NSLocalizedString("CRAM-MD5 encrypts authentication with binkd servers that advertise OPT CRAM-MD5. Enable Scheduled Auto-Poll to automatically poll your boss node at configured daily times.", comment: "")
            default:
                return nil
            }
        }
    }

    private enum FieldId: Int {
        case ftnAddrs = 100
        case uplinkFtnAddr
        case uplinkInetAddr
        case uplinkInetPort
        case uplinkPassword
        case packetPassword
        case nodelistAttributes
        case sysopName
        case stationName
        case location
        case useCramMD5
        case autoTossAfterPoll
        case connectionTimeout
        case autoPollEnabled
        case autoPollTimes
        case origin
        case tearline
        case codepage
        case replaceRussianN
        case newMessageHeader
        case replyHeader
        case signature
        case fontSize
        case useFixedWidthFont
        case appearanceMode
        case maxMsgNumber
        case resetDefaults
    }

    private struct TextRowConfig {
        let field: FieldId
        let title: String
        let placeholder: String
        let keyboardType: UIKeyboardType
        let autocapitalization: UITextAutocapitalizationType
        let isSecure: Bool
    }

    private var draft: SettingsHelper.RawSettings = SettingsHelper.loadRawSettings()
    private var showPasswords = false

    init() {
        super.init(style: .grouped)
    }

    required init?(coder aDecoder: NSCoder) {
        super.init(coder: aDecoder)
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = AfterShockTheme.screenBackground
        tableView.backgroundColor = AfterShockTheme.screenBackground
        tableView.separatorColor = AfterShockTheme.rowSeparator

        AfterShockTheme.configureActionBar(
            for: self,
            title: NSLocalizedString("Settings", comment: ""),
            showBack: true
        )

        navigationItem.rightBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .save,
            target: self,
            action: #selector(saveTapped)
        )

        tableView.keyboardDismissMode = .interactive
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 64
        tableView.register(SettingsTextFieldCell.self, forCellReuseIdentifier: SettingsTextFieldCell.reuseIdentifier)
        tableView.register(SettingsTextViewCell.self, forCellReuseIdentifier: SettingsTextViewCell.reuseIdentifier)
        tableView.register(SettingsSwitchCell.self, forCellReuseIdentifier: SettingsSwitchCell.reuseIdentifier)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        tableView.reloadData()
    }

    // MARK: - Actions

    private func applyAppearancePreferencesImmediately() {
        SettingsHelper.persistAppearancePreferences(
            fontSize: draft.fontSize,
            useFixedWidthFont: draft.useFixedWidthFont,
            appearanceMode: draft.appearanceMode
        )
        AfterShockTheme.applyAppearance(mode: draft.appearanceMode)
    }

    @objc private func saveTapped() {
        view.endEditing(true)
        do {
            let validated = try SettingsHelper.saveSettings(draft)
            AfterShockTheme.applyAppearance(mode: validated.appearanceMode)
            let nodeStr = validated.primaryAddress?.string4D ?? "-"
            let bossStr = validated.uplinkFtnAddress.string4D
            Logger.instance.log(message: "Settings saved: Node \(nodeStr) -> Boss \(bossStr) (\(validated.uplinkInetAddress):\(validated.uplinkInetPort))")

            let alert = UIAlertController(
                title: NSLocalizedString("Settings Saved", comment: ""),
                message: String(
                    format: NSLocalizedString("Your node %@ is configured to poll boss %@ at %@:%d.", comment: ""),
                    nodeStr,
                    bossStr,
                    validated.uplinkInetAddress,
                    validated.uplinkInetPort
                ),
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default, handler: nil))
            present(alert, animated: true, completion: nil)
        } catch let error as SettingsHelper.SettingsError {
            let msg = SettingsHelper.getErrorMessage(error: error)
            let alert = UIAlertController(
                title: NSLocalizedString("Invalid Setting", comment: ""),
                message: msg,
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default, handler: nil))
            present(alert, animated: true, completion: nil)
        } catch {
            let alert = UIAlertController(
                title: NSLocalizedString("Error", comment: ""),
                message: error.localizedDescription,
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default, handler: nil))
            present(alert, animated: true, completion: nil)
        }
    }

    private func confirmResetDefaults() {
        let alert = UIAlertController(
            title: NSLocalizedString("Reset Settings", comment: ""),
            message: NSLocalizedString("Reset all fields to their default values? Tap Save afterward to persist.", comment: ""),
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: NSLocalizedString("Reset", comment: ""), style: .destructive, handler: { [weak self] _ in
            guard let self = self else { return }
            self.draft = SettingsHelper.RawSettings.defaults()
            self.applyAppearancePreferencesImmediately()
            self.tableView.reloadData()
        }))
        present(alert, animated: true, completion: nil)
    }

    // MARK: - Section Rows Mapping

    private func fields(for section: Section) -> [FieldId] {
        switch section {
        case .fidoNetwork:
            return [
                .ftnAddrs,
                .uplinkFtnAddr,
                .uplinkInetAddr,
                .uplinkInetPort,
                .uplinkPassword,
                .packetPassword,
                .nodelistAttributes
            ]
        case .identity:
            return [.sysopName, .stationName, .location]
        case .binkdOptions:
            return [.useCramMD5, .autoTossAfterPoll, .connectionTimeout, .autoPollEnabled, .autoPollTimes]
        case .composing:
            return [
                .origin,
                .tearline,
                .codepage,
                .replaceRussianN,
                .newMessageHeader,
                .replyHeader,
                .signature
            ]
        case .appearanceAndStorage:
            return [.appearanceMode, .fontSize, .useFixedWidthFont, .maxMsgNumber]
        case .actions:
            return [.resetDefaults]
        }
    }

    private func textConfig(for field: FieldId) -> TextRowConfig? {
        switch field {
        case .ftnAddrs:
            return TextRowConfig(
                field: field,
                title: NSLocalizedString("Your FidoNet Node Number", comment: ""),
                placeholder: "e.g. 2:292/854.1",
                keyboardType: .numbersAndPunctuation,
                autocapitalization: .none,
                isSecure: false
            )
        case .uplinkFtnAddr:
            return TextRowConfig(
                field: field,
                title: NSLocalizedString("Boss Node Number", comment: ""),
                placeholder: "e.g. 2:292/854",
                keyboardType: .numbersAndPunctuation,
                autocapitalization: .none,
                isSecure: false
            )
        case .uplinkInetAddr:
            return TextRowConfig(
                field: field,
                title: NSLocalizedString("Boss Hostname / IP", comment: ""),
                placeholder: "e.g. binkd.example.org",
                keyboardType: .URL,
                autocapitalization: .none,
                isSecure: false
            )
        case .uplinkInetPort:
            return TextRowConfig(
                field: field,
                title: NSLocalizedString("Boss Binkp TCP Port", comment: ""),
                placeholder: "24554",
                keyboardType: .numberPad,
                autocapitalization: .none,
                isSecure: false
            )
        case .uplinkPassword:
            return TextRowConfig(
                field: field,
                title: NSLocalizedString("Boss Session Password", comment: ""),
                placeholder: NSLocalizedString("Binkp password", comment: ""),
                keyboardType: .asciiCapable,
                autocapitalization: .none,
                isSecure: true
            )
        case .packetPassword:
            return TextRowConfig(
                field: field,
                title: NSLocalizedString("Packet Password (max 8)", comment: ""),
                placeholder: NSLocalizedString("Optional (defaults to session pwd)", comment: ""),
                keyboardType: .asciiCapable,
                autocapitalization: .none,
                isSecure: true
            )
        case .nodelistAttributes:
            return TextRowConfig(
                field: field,
                title: NSLocalizedString("Station Attributes (NDL)", comment: ""),
                placeholder: "115200,TCP,BINKP",
                keyboardType: .asciiCapable,
                autocapitalization: .allCharacters,
                isSecure: false
            )
        case .sysopName:
            return TextRowConfig(
                field: field,
                title: NSLocalizedString("Your Name (Sysop)", comment: ""),
                placeholder: "John Doe",
                keyboardType: .default,
                autocapitalization: .words,
                isSecure: false
            )
        case .stationName:
            return TextRowConfig(
                field: field,
                title: NSLocalizedString("Station Name", comment: ""),
                placeholder: "AfterShock Point",
                keyboardType: .default,
                autocapitalization: .sentences,
                isSecure: false
            )
        case .location:
            return TextRowConfig(
                field: field,
                title: NSLocalizedString("Station Location", comment: ""),
                placeholder: "Brussels, Belgium",
                keyboardType: .default,
                autocapitalization: .words,
                isSecure: false
            )
        case .connectionTimeout:
            return TextRowConfig(
                field: field,
                title: NSLocalizedString("Connection Timeout (sec)", comment: ""),
                placeholder: "30",
                keyboardType: .numberPad,
                autocapitalization: .none,
                isSecure: false
            )
        case .origin:
            return TextRowConfig(
                field: field,
                title: NSLocalizedString("Origin", comment: ""),
                placeholder: NSLocalizedString("Up to 56 characters", comment: ""),
                keyboardType: .default,
                autocapitalization: .sentences,
                isSecure: false
            )
        case .tearline:
            return TextRowConfig(
                field: field,
                title: NSLocalizedString("Custom Tearline", comment: ""),
                placeholder: NSLocalizedString("Optional tearline", comment: ""),
                keyboardType: .default,
                autocapitalization: .sentences,
                isSecure: false
            )
        case .newMessageHeader:
            return TextRowConfig(
                field: field,
                title: NSLocalizedString("New Message Header", comment: ""),
                placeholder: NSLocalizedString("e.g. Hello %to%!", comment: ""),
                keyboardType: .default,
                autocapitalization: .sentences,
                isSecure: false
            )
        case .replyHeader:
            return TextRowConfig(
                field: field,
                title: NSLocalizedString("Reply Header", comment: ""),
                placeholder: NSLocalizedString("e.g. On %date%, %from% wrote:", comment: ""),
                keyboardType: .default,
                autocapitalization: .sentences,
                isSecure: false
            )
        case .signature:
            return TextRowConfig(
                field: field,
                title: NSLocalizedString("Signature", comment: ""),
                placeholder: NSLocalizedString("e.g. Best regards, ...", comment: ""),
                keyboardType: .default,
                autocapitalization: .sentences,
                isSecure: false
            )
        case .maxMsgNumber:
            return TextRowConfig(
                field: field,
                title: NSLocalizedString("Max Messages per Area", comment: ""),
                placeholder: "300",
                keyboardType: .numberPad,
                autocapitalization: .none,
                isSecure: false
            )
        default:
            return nil
        }
    }

    private func value(for field: FieldId) -> String {
        switch field {
        case .ftnAddrs: return draft.ftnAddrs
        case .uplinkFtnAddr: return draft.uplinkFtnAddr
        case .uplinkInetAddr: return draft.uplinkInetAddr
        case .uplinkInetPort: return draft.uplinkInetPort
        case .uplinkPassword: return draft.uplinkPassword
        case .packetPassword: return draft.packetPassword
        case .nodelistAttributes: return draft.nodelistAttributes
        case .sysopName: return draft.sysopName
        case .stationName: return draft.stationName
        case .location: return draft.location
        case .connectionTimeout: return draft.connectionTimeout
        case .origin: return draft.origin
        case .tearline: return draft.tearline
        case .newMessageHeader: return draft.newMessageHeader
        case .replyHeader: return draft.replyHeader
        case .signature: return draft.signature
        case .maxMsgNumber: return draft.maxMsgNumber
        default: return ""
        }
    }

    private func setValue(_ text: String, for field: FieldId) {
        switch field {
        case .ftnAddrs: draft.ftnAddrs = text
        case .uplinkFtnAddr: draft.uplinkFtnAddr = text
        case .uplinkInetAddr: draft.uplinkInetAddr = text
        case .uplinkInetPort: draft.uplinkInetPort = text
        case .uplinkPassword: draft.uplinkPassword = text
        case .packetPassword: draft.packetPassword = text
        case .nodelistAttributes: draft.nodelistAttributes = text
        case .sysopName: draft.sysopName = text
        case .stationName: draft.stationName = text
        case .location: draft.location = text
        case .connectionTimeout: draft.connectionTimeout = text
        case .origin: draft.origin = text
        case .tearline: draft.tearline = text
        case .newMessageHeader: draft.newMessageHeader = text
        case .replyHeader: draft.replyHeader = text
        case .signature: draft.signature = text
        case .maxMsgNumber: draft.maxMsgNumber = text
        default: break
        }
    }

    // MARK: - UITableViewDataSource

    override func numberOfSections(in tableView: UITableView) -> Int {
        return Section.allCases.count
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        guard let sec = Section(rawValue: section) else { return 0 }
        return fields(for: sec).count
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return Section(rawValue: section)?.title
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        return Section(rawValue: section)?.footer
    }

    private func isMultilineField(_ field: FieldId) -> Bool {
        switch field {
        case .newMessageHeader, .replyHeader, .signature:
            return true
        default:
            return false
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard let sec = Section(rawValue: indexPath.section) else {
            return UITableViewCell()
        }
        let field = fields(for: sec)[indexPath.row]

        if let config = textConfig(for: field) {
            if isMultilineField(field) {
                let cell = tableView.dequeueReusableCell(withIdentifier: SettingsTextViewCell.reuseIdentifier, for: indexPath) as! SettingsTextViewCell
                cell.configure(
                    title: config.title,
                    value: value(for: field),
                    placeholder: config.placeholder,
                    keyboardType: config.keyboardType,
                    autocapitalization: config.autocapitalization,
                    onTextChanged: { [weak self] newText in
                        self?.setValue(newText, for: field)
                    },
                    onHeightChanged: { [weak self] in
                        guard let tableView = self?.tableView else { return }
                        UIView.performWithoutAnimation {
                            tableView.beginUpdates()
                            tableView.endUpdates()
                        }
                    }
                )
                return cell
            }

            let cell = tableView.dequeueReusableCell(withIdentifier: SettingsTextFieldCell.reuseIdentifier, for: indexPath) as! SettingsTextFieldCell
            cell.configure(
                title: config.title,
                value: value(for: field),
                placeholder: config.placeholder,
                keyboardType: config.keyboardType,
                autocapitalization: config.autocapitalization,
                isSecure: config.isSecure,
                showPassword: showPasswords,
                onTextChanged: { [weak self] newText in
                    self?.setValue(newText, for: field)
                },
                onTogglePassword: config.isSecure ? { [weak self] in
                    guard let self = self else { return }
                    self.showPasswords.toggle()
                    self.tableView.reloadSections(IndexSet(integer: Section.fidoNetwork.rawValue), with: .none)
                } : nil
            )
            return cell
        }

        switch field {
        case .useCramMD5:
            let cell = tableView.dequeueReusableCell(withIdentifier: SettingsSwitchCell.reuseIdentifier, for: indexPath) as! SettingsSwitchCell
            cell.configure(title: NSLocalizedString("Use CRAM-MD5 Authentication", comment: ""), isOn: draft.useCramMD5) { [weak self] isOn in
                self?.draft.useCramMD5 = isOn
            }
            return cell

        case .autoTossAfterPoll:
            let cell = tableView.dequeueReusableCell(withIdentifier: SettingsSwitchCell.reuseIdentifier, for: indexPath) as! SettingsSwitchCell
            cell.configure(title: NSLocalizedString("Auto-Toss After Poll", comment: ""), isOn: draft.autoTossAfterPoll) { [weak self] isOn in
                self?.draft.autoTossAfterPoll = isOn
            }
            return cell

        case .autoPollEnabled:
            let cell = tableView.dequeueReusableCell(withIdentifier: SettingsSwitchCell.reuseIdentifier, for: indexPath) as! SettingsSwitchCell
            cell.configure(title: NSLocalizedString("Scheduled Auto-Poll", comment: ""), isOn: draft.autoPollEnabled) { [weak self] isOn in
                self?.draft.autoPollEnabled = isOn
            }
            return cell

        case .autoPollTimes:
            let cell = makeValueCell()
            cell.textLabel?.text = NSLocalizedString("Scheduled Poll Times", comment: "")
            let parsed = (try? ScheduledPollTime.parseList(draft.autoPollTimes)) ?? []
            cell.detailTextLabel?.text = parsed.isEmpty
                ? NSLocalizedString("None", comment: "")
                : ScheduledPollTime.formatList(parsed)
            return cell

        case .replaceRussianN:
            let cell = tableView.dequeueReusableCell(withIdentifier: SettingsSwitchCell.reuseIdentifier, for: indexPath) as! SettingsSwitchCell
            cell.configure(title: NSLocalizedString("Replace Russian Н with H (CP866)", comment: ""), isOn: draft.replaceRussianN) { [weak self] isOn in
                self?.draft.replaceRussianN = isOn
            }
            return cell

        case .codepage:
            let cell = makeValueCell()
            cell.textLabel?.text = NSLocalizedString("Codepage", comment: "")
            let match = SettingsHelper.SUPPORTED_CODEPAGES.first { $0.value == draft.codepage }
            cell.detailTextLabel?.text = match.map { NSLocalizedString($0.title, comment: "") } ?? draft.codepage
            return cell

        case .appearanceMode:
            let cell = makeValueCell()
            cell.textLabel?.text = NSLocalizedString("Appearance", comment: "")
            let match = SettingsHelper.SUPPORTED_APPEARANCE_MODES.first { $0.value == draft.appearanceMode }
            cell.detailTextLabel?.text = match.map { NSLocalizedString($0.title, comment: "") } ?? NSLocalizedString("System Default", comment: "")
            return cell

        case .fontSize:
            let cell = makeValueCell()
            cell.textLabel?.text = NSLocalizedString("Message Font Size", comment: "")
            cell.detailTextLabel?.text = "\(draft.fontSize) pt"
            return cell

        case .useFixedWidthFont:
            let cell = tableView.dequeueReusableCell(withIdentifier: SettingsSwitchCell.reuseIdentifier, for: indexPath) as! SettingsSwitchCell
            cell.configure(title: NSLocalizedString("Use Fixed-Width Font", comment: ""), isOn: draft.useFixedWidthFont) { [weak self] isOn in
                guard let self = self else { return }
                self.draft.useFixedWidthFont = isOn
                self.applyAppearancePreferencesImmediately()
            }
            return cell

        case .resetDefaults:
            let cell = UITableViewCell(style: .default, reuseIdentifier: "ActionCell")
            cell.backgroundColor = AfterShockTheme.groupedCellBackground
            let selectedBg = UIView()
            selectedBg.backgroundColor = AfterShockTheme.cellSelected
            cell.selectedBackgroundView = selectedBg
            cell.textLabel?.text = NSLocalizedString("Reset to Default Values", comment: "")
            cell.textLabel?.textColor = AfterShockTheme.destructiveRed
            cell.textLabel?.textAlignment = .center
            return cell

        default:
            return UITableViewCell()
        }
    }

    private func makeValueCell() -> UITableViewCell {
        let cell = UITableViewCell(style: .value1, reuseIdentifier: "ValueCell")
        cell.backgroundColor = AfterShockTheme.groupedCellBackground
        let selectedBg = UIView()
        selectedBg.backgroundColor = AfterShockTheme.cellSelected
        cell.selectedBackgroundView = selectedBg
        cell.textLabel?.textColor = AfterShockTheme.primaryText
        cell.detailTextLabel?.textColor = AfterShockTheme.secondaryText
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    // MARK: - UITableViewDelegate

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard let sec = Section(rawValue: indexPath.section) else { return }
        let field = fields(for: sec)[indexPath.row]

        switch field {
        case .autoPollTimes:
            let currentTimes = (try? ScheduledPollTime.parseList(draft.autoPollTimes)) ?? []
            let editor = ScheduledPollTimesViewController(times: currentTimes) { [weak self] updated in
                self?.draft.autoPollTimes = ScheduledPollTime.formatList(updated)
                self?.tableView.reloadData()
            }
            navigationController?.pushViewController(editor, animated: true)

        case .codepage:
            let options = SettingsHelper.SUPPORTED_CODEPAGES.map { ($0.value, NSLocalizedString($0.title, comment: "")) }
            let picker = OptionSelectionViewController(
                title: NSLocalizedString("Codepage", comment: ""),
                options: options,
                selectedValue: draft.codepage
            ) { [weak self] selected in
                self?.draft.codepage = selected
                self?.tableView.reloadData()
            }
            navigationController?.pushViewController(picker, animated: true)

        case .appearanceMode:
            let options = SettingsHelper.SUPPORTED_APPEARANCE_MODES.map { ($0.value, NSLocalizedString($0.title, comment: "")) }
            let picker = OptionSelectionViewController(
                title: NSLocalizedString("Appearance", comment: ""),
                options: options,
                selectedValue: draft.appearanceMode
            ) { [weak self] selected in
                guard let self = self else { return }
                self.draft.appearanceMode = selected
                self.applyAppearancePreferencesImmediately()
                self.tableView.reloadData()
            }
            navigationController?.pushViewController(picker, animated: true)

        case .fontSize:
            let options = SettingsHelper.SUPPORTED_FONT_SIZES.map { (String($0), "\($0) pt") }
            let picker = OptionSelectionViewController(
                title: NSLocalizedString("Message Font Size", comment: ""),
                options: options,
                selectedValue: String(draft.fontSize)
            ) { [weak self] selected in
                if let parsed = Int(selected) {
                    self?.draft.fontSize = parsed
                    self?.applyAppearancePreferencesImmediately()
                    self?.tableView.reloadData()
                }
            }
            navigationController?.pushViewController(picker, animated: true)

        case .resetDefaults:
            confirmResetDefaults()

        default:
            if let cell = tableView.cellForRow(at: indexPath) as? SettingsTextFieldCell {
                cell.focusTextField()
            } else if let cell = tableView.cellForRow(at: indexPath) as? SettingsTextViewCell {
                cell.focusTextView()
            }
        }
    }
}

// MARK: - Reusable Settings Cells

private final class SettingsTextFieldCell: UITableViewCell, UITextFieldDelegate {

    static let reuseIdentifier = "SettingsTextFieldCell"

    private let titleLabel = UILabel()
    private let textField = UITextField()
    private let toggleButton = UIButton(type: .system)
    private var onTextChanged: ((String) -> Void)?
    private var onTogglePassword: (() -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        backgroundColor = AfterShockTheme.groupedCellBackground
        contentView.backgroundColor = AfterShockTheme.groupedCellBackground

        titleLabel.font = UIFont.systemFont(ofSize: 12, weight: .semibold)
        titleLabel.textColor = AfterShockTheme.secondaryText
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        textField.font = UIFont.systemFont(ofSize: 16)
        textField.textColor = AfterShockTheme.primaryText
        textField.borderStyle = .none
        textField.autocorrectionType = .no
        textField.spellCheckingType = .no
        textField.clearButtonMode = .whileEditing
        textField.returnKeyType = .done
        textField.delegate = self
        textField.addTarget(self, action: #selector(editingChanged), for: .editingChanged)
        textField.translatesAutoresizingMaskIntoConstraints = false

        let toolbar = UIToolbar()
        toolbar.sizeToFit()
        let flex = UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil)
        let done = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(dismissKeyboard))
        toolbar.items = [flex, done]
        textField.inputAccessoryView = toolbar

        toggleButton.titleLabel?.font = UIFont.systemFont(ofSize: 13)
        toggleButton.setTitleColor(AfterShockTheme.accentBlue, for: .normal)
        toggleButton.addTarget(self, action: #selector(togglePasswordTapped), for: .touchUpInside)
        toggleButton.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(titleLabel)
        contentView.addSubview(textField)
        contentView.addSubview(toggleButton)

        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 8),
            titleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            titleLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),

            textField.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 4),
            textField.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            textField.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -10),
            textField.heightAnchor.constraint(greaterThanOrEqualToConstant: 26),

            toggleButton.centerYAnchor.constraint(equalTo: textField.centerYAnchor),
            toggleButton.leadingAnchor.constraint(equalTo: textField.trailingAnchor, constant: 8),
            toggleButton.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16)
        ])
        toggleButton.setContentHuggingPriority(.required, for: .horizontal)
        toggleButton.setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(
        title: String,
        value: String,
        placeholder: String,
        keyboardType: UIKeyboardType,
        autocapitalization: UITextAutocapitalizationType,
        isSecure: Bool,
        showPassword: Bool,
        onTextChanged: @escaping (String) -> Void,
        onTogglePassword: (() -> Void)?
    ) {
        titleLabel.text = title
        textField.text = value
        textField.attributedPlaceholder = NSAttributedString(
            string: placeholder,
            attributes: [.foregroundColor: AfterShockTheme.secondaryText]
        )
        textField.keyboardType = keyboardType
        textField.autocapitalizationType = autocapitalization
        textField.isSecureTextEntry = isSecure && !showPassword
        self.onTextChanged = onTextChanged
        self.onTogglePassword = onTogglePassword

        if isSecure {
            toggleButton.isHidden = false
            toggleButton.setTitle(showPassword ? NSLocalizedString("Hide", comment: "") : NSLocalizedString("Show", comment: ""), for: .normal)
        } else {
            toggleButton.isHidden = true
            toggleButton.setTitle("", for: .normal)
        }
    }

    func focusTextField() {
        textField.becomeFirstResponder()
    }

    @objc private func editingChanged() {
        onTextChanged?(textField.text ?? "")
    }

    @objc private func togglePasswordTapped() {
        onTogglePassword?()
    }

    @objc private func dismissKeyboard() {
        textField.resignFirstResponder()
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }
}

private final class SettingsTextViewCell: UITableViewCell, UITextViewDelegate {

    static let reuseIdentifier = "SettingsTextViewCell"

    private let titleLabel = UILabel()
    private let textView = UITextView()
    private let placeholderLabel = UILabel()
    private var onTextChanged: ((String) -> Void)?
    private var onHeightChanged: (() -> Void)?
    private var lastReportedHeight: CGFloat = 0

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        backgroundColor = AfterShockTheme.groupedCellBackground
        contentView.backgroundColor = AfterShockTheme.groupedCellBackground

        titleLabel.font = UIFont.systemFont(ofSize: 12, weight: .semibold)
        titleLabel.textColor = AfterShockTheme.secondaryText
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        textView.font = UIFont.systemFont(ofSize: 16)
        textView.textColor = AfterShockTheme.primaryText
        textView.backgroundColor = AfterShockTheme.fieldBackground
        textView.layer.borderWidth = 0.5
        textView.layer.borderColor = AfterShockTheme.fieldBorder.cgColor
        textView.layer.cornerRadius = 4.0
        textView.isScrollEnabled = false
        textView.returnKeyType = .default
        textView.textContainerInset = UIEdgeInsets(top: 6, left: 4, bottom: 6, right: 4)
        textView.delegate = self
        textView.translatesAutoresizingMaskIntoConstraints = false

        placeholderLabel.font = UIFont.systemFont(ofSize: 16)
        placeholderLabel.textColor = AfterShockTheme.secondaryText
        placeholderLabel.numberOfLines = 0
        placeholderLabel.isUserInteractionEnabled = false
        placeholderLabel.translatesAutoresizingMaskIntoConstraints = false

        let toolbar = UIToolbar()
        toolbar.sizeToFit()
        let flex = UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil)
        let done = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(dismissKeyboard))
        toolbar.items = [flex, done]
        textView.inputAccessoryView = toolbar

        contentView.addSubview(titleLabel)
        contentView.addSubview(textView)
        textView.addSubview(placeholderLabel)

        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 8),
            titleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            titleLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),

            textView.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 6),
            textView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            textView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            textView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -10),
            textView.heightAnchor.constraint(greaterThanOrEqualToConstant: 64),

            placeholderLabel.topAnchor.constraint(equalTo: textView.topAnchor, constant: 6),
            placeholderLabel.leadingAnchor.constraint(equalTo: textView.leadingAnchor, constant: 9),
            placeholderLabel.trailingAnchor.constraint(lessThanOrEqualTo: textView.trailingAnchor, constant: -9)
        ])
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if #available(iOS 13.0, *) {
            if traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection) {
                textView.layer.borderColor = AfterShockTheme.fieldBorder.cgColor
            }
        }
    }

    func configure(
        title: String,
        value: String,
        placeholder: String,
        keyboardType: UIKeyboardType,
        autocapitalization: UITextAutocapitalizationType,
        onTextChanged: @escaping (String) -> Void,
        onHeightChanged: @escaping () -> Void
    ) {
        titleLabel.text = title
        textView.text = value
        placeholderLabel.text = placeholder
        placeholderLabel.isHidden = !value.isEmpty
        textView.keyboardType = keyboardType
        textView.autocapitalizationType = autocapitalization
        textView.layer.borderColor = AfterShockTheme.fieldBorder.cgColor
        self.onTextChanged = onTextChanged
        self.onHeightChanged = onHeightChanged
        self.lastReportedHeight = 0
    }

    func focusTextView() {
        textView.becomeFirstResponder()
    }

    @objc private func dismissKeyboard() {
        textView.resignFirstResponder()
    }

    func textViewDidChange(_ textView: UITextView) {
        let current = textView.text ?? ""
        placeholderLabel.isHidden = !current.isEmpty
        onTextChanged?(current)

        let fittingSize = textView.sizeThatFits(CGSize(width: textView.bounds.width, height: .greatestFiniteMagnitude))
        let newHeight = max(64.0, ceil(fittingSize.height))
        if abs(newHeight - lastReportedHeight) > 1.0 {
            lastReportedHeight = newHeight
            onHeightChanged?()
        }
    }
}

private final class SettingsSwitchCell: UITableViewCell {

    static let reuseIdentifier = "SettingsSwitchCell"
    private let toggleSwitch = UISwitch()
    private var onChanged: ((Bool) -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        backgroundColor = AfterShockTheme.groupedCellBackground
        contentView.backgroundColor = AfterShockTheme.groupedCellBackground
        accessoryView = toggleSwitch
        toggleSwitch.addTarget(self, action: #selector(switchChanged), for: .valueChanged)
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(title: String, isOn: Bool, onChanged: @escaping (Bool) -> Void) {
        textLabel?.text = title
        textLabel?.textColor = AfterShockTheme.primaryText
        textLabel?.numberOfLines = 0
        toggleSwitch.isOn = isOn
        self.onChanged = onChanged
    }

    @objc private func switchChanged() {
        onChanged?(toggleSwitch.isOn)
    }
}

// MARK: - Option Selection Helper

private final class OptionSelectionViewController: UITableViewController {

    private let headerTitle: String
    private let options: [(value: String, title: String)]
    private var selectedValue: String
    private let onSelect: (String) -> Void

    init(title: String, options: [(value: String, title: String)], selectedValue: String, onSelect: @escaping (String) -> Void) {
        self.headerTitle = title
        self.options = options
        self.selectedValue = selectedValue
        self.onSelect = onSelect
        super.init(style: .grouped)
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = AfterShockTheme.screenBackground
        tableView.backgroundColor = AfterShockTheme.screenBackground
        tableView.separatorColor = AfterShockTheme.rowSeparator
        AfterShockTheme.configureActionBar(for: self, title: headerTitle, showBack: true)
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return options.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: "OptionCell")
        cell.backgroundColor = AfterShockTheme.groupedCellBackground
        let selectedBg = UIView()
        selectedBg.backgroundColor = AfterShockTheme.cellSelected
        cell.selectedBackgroundView = selectedBg
        let option = options[indexPath.row]
        cell.textLabel?.text = option.title
        cell.textLabel?.textColor = AfterShockTheme.primaryText
        cell.tintColor = AfterShockTheme.accentBlue
        cell.accessoryType = (option.value == selectedValue) ? .checkmark : .none
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        let chosen = options[indexPath.row]
        selectedValue = chosen.value
        onSelect(chosen.value)
        navigationController?.popViewController(animated: true)
    }
}
