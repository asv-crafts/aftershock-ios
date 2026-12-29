//
//  AreasViewController.swift
//  Aftershock
//
//  Lists FidoNet Echomail areas in the AfterShock Android Holo Light layout:
//  uppercase dark-maroon area tag, indented unread/total counter, right-aligned
//  area description, unread indicator dot, and clean ActionBar.
//

import UIKit
import MobileCoreServices

final class AreasViewController: UITableViewController, UIDocumentPickerDelegate {

    private var echoAreas: [MessageArea] = []

    init() {
        super.init(style: .plain)
    }

    required init?(coder aDecoder: NSCoder) {
        super.init(coder: aDecoder)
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
        tableView.estimatedRowHeight = 62
        tableView.register(EchoAreaCell.self, forCellReuseIdentifier: EchoAreaCell.reuseIdentifier)

        AfterShockTheme.configureActionBar(for: self, title: "AfterShock", showBack: true)

        let overflowItem = UIBarButtonItem(
            image: AfterShockIcons.overflowMenuIcon(),
            style: .plain,
            target: self,
            action: #selector(actionsTapped)
        )
        overflowItem.accessibilityLabel = NSLocalizedString("More options", comment: "")
        navigationItem.rightBarButtonItem = overflowItem

        let refresh = UIRefreshControl()
        refresh.tintColor = AfterShockTheme.actionBarIconTint
        refresh.addTarget(self, action: #selector(refreshPulled), for: .valueChanged)
        refreshControl = refresh

        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
        tableView.addGestureRecognizer(longPress)

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(reloadAreas),
            name: MailStorage.didUpdateNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(pollStateChanged),
            name: PollManager.stateChangedNotification,
            object: nil
        )

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(reloadAreas),
            name: GlobalSettings.settingsChangedNotification,
            object: nil
        )

        reloadAreas()
        pollStateChanged()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        reloadAreas()
    }

    @objc private func reloadAreas() {
        if !Thread.isMainThread {
            DispatchQueue.main.async { [weak self] in
                self?.reloadAreas()
            }
            return
        }
        echoAreas = MailStorage.shared.getAreas().filter { !$0.isNetmailFolder }
        tableView.reloadData()

        if echoAreas.isEmpty {
            let label = UILabel()
            label.text = NSLocalizedString("No echo areas yet.\nPoll your uplink or tap ⋮ to add an echo area.", comment: "")
            label.numberOfLines = 0
            label.textAlignment = .center
            label.font = UIFont.systemFont(ofSize: 15)
            label.textColor = AfterShockTheme.secondaryText
            tableView.backgroundView = label
        } else {
            tableView.backgroundView = nil
        }
    }

    @objc private func pollStateChanged() {
        if !Thread.isMainThread {
            DispatchQueue.main.async { [weak self] in
                self?.pollStateChanged()
            }
            return
        }
        if !PollManager.shared.isBusy {
            refreshControl?.endRefreshing()
        }
    }

    @objc private func refreshPulled() {
        if PollManager.shared.isBusy {
            refreshControl?.endRefreshing()
            return
        }
        PollManager.shared.startPoll { [weak self] _ in
            self?.refreshControl?.endRefreshing()
            self?.reloadAreas()
        }
    }

    @objc private func actionsTapped() {
        let sheet = UIAlertController(
            title: nil,
            message: nil,
            preferredStyle: .actionSheet
        )
        sheet.addAction(UIAlertAction(title: NSLocalizedString("Add Echo Area", comment: ""), style: .default, handler: { [weak self] _ in
            self?.promptAddArea()
        }))
        sheet.addAction(UIAlertAction(title: NSLocalizedString("Poll uplink", comment: ""), style: .default, handler: { [weak self] _ in
            self?.pollUplink()
        }))
        sheet.addAction(UIAlertAction(title: NSLocalizedString("Toss Inbound Packets", comment: ""), style: .default, handler: { [weak self] _ in
            PollManager.shared.tossInboundNow { _ in
                self?.reloadAreas()
            }
        }))
        sheet.addAction(UIAlertAction(title: NSLocalizedString("Import .PKT or Mail Bundle", comment: ""), style: .default, handler: { [weak self] _ in
            self?.presentDocumentPicker()
        }))
        sheet.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel, handler: nil))

        if let popover = sheet.popoverPresentationController {
            popover.barButtonItem = navigationItem.rightBarButtonItem
        }
        present(sheet, animated: true, completion: nil)
    }

    @objc private func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
        guard recognizer.state == .began else { return }
        let point = recognizer.location(in: tableView)
        guard let indexPath = tableView.indexPathForRow(at: point),
              indexPath.row < echoAreas.count else { return }

        let area = echoAreas[indexPath.row]
        let sheet = UIAlertController(title: area.tag, message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: NSLocalizedString("Edit Area Description", comment: ""), style: .default, handler: { [weak self] _ in
            self?.promptEditDescription(for: area)
        }))
        sheet.addAction(UIAlertAction(title: NSLocalizedString("Read All", comment: ""), style: .default, handler: { [weak self] _ in
            MailStorage.shared.markAllRead(inArea: area.tag)
            self?.reloadAreas()
        }))
        sheet.addAction(UIAlertAction(title: NSLocalizedString("Delete", comment: ""), style: .destructive, handler: { [weak self] _ in
            MailStorage.shared.deleteArea(tag: area.tag)
            self?.reloadAreas()
        }))
        sheet.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel, handler: nil))

        if let popover = sheet.popoverPresentationController, let cell = tableView.cellForRow(at: indexPath) {
            popover.sourceView = cell
            popover.sourceRect = cell.bounds
        }
        present(sheet, animated: true, completion: nil)
    }

    private func pollUplink() {
        PollManager.shared.startPoll { [weak self] result in
            self?.reloadAreas()
            if case .failure(let error) = result {
                let message: String
                if let se = error as? SettingsHelper.SettingsError {
                    message = SettingsHelper.getErrorMessage(error: se)
                } else {
                    message = error.localizedDescription
                }
                let alert = UIAlertController(
                    title: NSLocalizedString("Poll Failed", comment: ""),
                    message: message,
                    preferredStyle: .alert
                )
                alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default, handler: nil))
                self?.present(alert, animated: true, completion: nil)
            }
        }
    }

    private func promptAddArea() {
        let alert = UIAlertController(
            title: NSLocalizedString("Add Echo Area", comment: ""),
            message: NSLocalizedString("Enter the FidoNet echo area tag (e.g. FIDOTEST or RU.FIDONET).", comment: ""),
            preferredStyle: .alert
        )
        alert.addTextField { tf in
            tf.placeholder = "AFTERSHOCK"
            tf.autocapitalizationType = .allCharacters
            tf.autocorrectionType = .no
        }
        alert.addTextField { tf in
            tf.placeholder = NSLocalizedString("Area Description", comment: "")
            tf.autocapitalizationType = .sentences
        }
        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: NSLocalizedString("Add", comment: ""), style: .default, handler: { [weak self] _ in
            guard let text = alert.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty else { return }
            let desc = alert.textFields?.count ?? 0 > 1 ? (alert.textFields?[1].text ?? "") : ""
            MailStorage.shared.ensureAreaExists(tag: text, description: desc)
            self?.reloadAreas()
        }))
        present(alert, animated: true, completion: nil)
    }

    private func promptEditDescription(for area: MessageArea) {
        let alert = UIAlertController(
            title: area.tag,
            message: NSLocalizedString("Area Description", comment: ""),
            preferredStyle: .alert
        )
        alert.addTextField { tf in
            tf.text = area.areaDescription
            tf.placeholder = NSLocalizedString("Area Description", comment: "")
            tf.autocapitalizationType = .sentences
        }
        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default, handler: { [weak self] _ in
            let desc = alert.textFields?.first?.text ?? ""
            MailStorage.shared.updateAreaDescription(tag: area.tag, description: desc)
            self?.reloadAreas()
        }))
        present(alert, animated: true, completion: nil)
    }

    private func presentDocumentPicker() {
        let types = [kUTTypeData as String, kUTTypeItem as String]
        let picker = UIDocumentPickerViewController(documentTypes: types, in: .import)
        picker.delegate = self
        present(picker, animated: true, completion: nil)
    }

    // MARK: - UIDocumentPickerDelegate

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        let processor = PacketProcessor(storage: .shared)
        do {
            let summary = try processor.importAndToss(fileURL: url)
            reloadAreas()
            let msg = String(
                format: NSLocalizedString("Processed %d packet(s): %d message(s) tossed, %d duplicate(s), %d bad.", comment: ""),
                summary.packetsProcessed,
                summary.messagesTossed,
                summary.duplicatesSkipped,
                summary.badPackets
            )
            let alert = UIAlertController(title: NSLocalizedString("Import Complete", comment: ""), message: msg, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default, handler: nil))
            present(alert, animated: true, completion: nil)
        } catch {
            let alert = UIAlertController(title: NSLocalizedString("Import Failed", comment: ""), message: error.localizedDescription, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default, handler: nil))
            present(alert, animated: true, completion: nil)
        }
    }

    // MARK: - UITableViewDataSource & Delegate

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return echoAreas.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: EchoAreaCell.reuseIdentifier, for: indexPath) as! EchoAreaCell
        let area = echoAreas[indexPath.row]
        let fontSize = AfterShockTheme.configuredFontSize
        cell.configure(area: area, baseFontSize: fontSize)
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let area = echoAreas[indexPath.row]
        let listVC = MessageListViewController(areaTag: area.tag)
        navigationController?.pushViewController(listVC, animated: true)
    }

    override func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        return true
    }

    override func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        if editingStyle == .delete {
            let area = echoAreas[indexPath.row]
            MailStorage.shared.deleteArea(tag: area.tag)
            reloadAreas()
        }
    }
}

// MARK: - EchoAreaCell (Matches AfterShock Android Screenshot 2)

private final class EchoAreaCell: UITableViewCell {

    static let reuseIdentifier = "EchoAreaCell"

    private let unreadDot = UIView()
    private let tagLabel = UILabel()
    private let countLabel = UILabel()
    private let descriptionLabel = UILabel()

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
        unreadDot.layer.cornerRadius = 4.0
        unreadDot.isHidden = true
        unreadDot.translatesAutoresizingMaskIntoConstraints = false

        tagLabel.textColor = AfterShockTheme.echoTagMaroon
        tagLabel.numberOfLines = 1
        tagLabel.lineBreakMode = .byTruncatingTail
        tagLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        tagLabel.translatesAutoresizingMaskIntoConstraints = false

        countLabel.textColor = AfterShockTheme.primaryText
        countLabel.numberOfLines = 1
        countLabel.translatesAutoresizingMaskIntoConstraints = false

        descriptionLabel.textColor = AfterShockTheme.primaryText
        descriptionLabel.textAlignment = .right
        descriptionLabel.numberOfLines = 2
        descriptionLabel.lineBreakMode = .byWordWrapping
        descriptionLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        descriptionLabel.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(unreadDot)
        contentView.addSubview(tagLabel)
        contentView.addSubview(countLabel)
        contentView.addSubview(descriptionLabel)

        NSLayoutConstraint.activate([
            unreadDot.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 12),
            unreadDot.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            unreadDot.widthAnchor.constraint(equalToConstant: 8),
            unreadDot.heightAnchor.constraint(equalToConstant: 8),

            tagLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 10),
            tagLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 32),

            countLabel.topAnchor.constraint(equalTo: tagLabel.bottomAnchor, constant: 4),
            countLabel.leadingAnchor.constraint(equalTo: tagLabel.leadingAnchor, constant: 5),
            countLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -10),

            descriptionLabel.leadingAnchor.constraint(greaterThanOrEqualTo: tagLabel.trailingAnchor, constant: 12),
            descriptionLabel.leadingAnchor.constraint(greaterThanOrEqualTo: countLabel.trailingAnchor, constant: 12),
            descriptionLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -14),
            descriptionLabel.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            descriptionLabel.topAnchor.constraint(greaterThanOrEqualTo: contentView.topAnchor, constant: 8),
            descriptionLabel.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -8)
        ])
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(area: MessageArea, baseFontSize: CGFloat) {
        let clampedTagSize = max(14.0, min(22.0, baseFontSize + 2.0))
        let clampedDetailSize = max(12.0, min(18.0, baseFontSize))

        unreadDot.isHidden = area.unreadCount == 0
        tagLabel.text = area.tag
        tagLabel.font = UIFont.systemFont(ofSize: clampedTagSize, weight: .regular)

        countLabel.text = "\(area.unreadCount)/\(area.totalCount)"
        countLabel.font = area.unreadCount > 0
            ? UIFont.systemFont(ofSize: clampedDetailSize, weight: .semibold)
            : UIFont.systemFont(ofSize: clampedDetailSize, weight: .regular)

        descriptionLabel.text = area.areaDescription
        descriptionLabel.font = UIFont.systemFont(ofSize: clampedDetailSize, weight: .regular)
    }
}
