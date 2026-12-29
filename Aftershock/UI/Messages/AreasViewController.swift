//
//  AreasViewController.swift
//  Aftershock
//
//  Lists FidoNet Netmail and Echomail areas with unread counts, plus packet import,
//  manual tossing, echo area creation, and boss polling triggers.
//

import UIKit
import MobileCoreServices

final class AreasViewController: UITableViewController, UIDocumentPickerDelegate {

    private var areas: [MessageArea] = []

    init() {
        super.init(style: .plain)
        self.title = NSLocalizedString("Areas", comment: "")
    }

    required init?(coder aDecoder: NSCoder) {
        super.init(coder: aDecoder)
        self.title = NSLocalizedString("Areas", comment: "")
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: NSLocalizedString("Poll", comment: ""),
            style: .plain,
            target: self,
            action: #selector(pollTapped)
        )
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .add,
            target: self,
            action: #selector(actionsTapped)
        )

        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(refreshPulled), for: .valueChanged)
        refreshControl = refresh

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
        areas = MailStorage.shared.getAreas()
        tableView.reloadData()
    }

    @objc private func pollStateChanged() {
        let busy = PollManager.shared.isBusy
        navigationItem.leftBarButtonItem?.isEnabled = !busy
        if !busy {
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

    @objc private func pollTapped() {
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

    @objc private func actionsTapped() {
        let sheet = UIAlertController(
            title: NSLocalizedString("FidoNet Actions", comment: ""),
            message: nil,
            preferredStyle: .actionSheet
        )
        sheet.addAction(UIAlertAction(title: NSLocalizedString("Write Netmail", comment: ""), style: .default, handler: { [weak self] _ in
            let composeVC = ComposeMessageViewController(areaTag: MailStorage.netmailTag, replyTo: nil)
            let nav = UINavigationController(rootViewController: composeVC)
            self?.present(nav, animated: true, completion: nil)
        }))
        sheet.addAction(UIAlertAction(title: NSLocalizedString("Add Echo Area", comment: ""), style: .default, handler: { [weak self] _ in
            self?.promptAddArea()
        }))
        sheet.addAction(UIAlertAction(title: NSLocalizedString("Import .PKT or Mail Bundle", comment: ""), style: .default, handler: { [weak self] _ in
            self?.presentDocumentPicker()
        }))
        sheet.addAction(UIAlertAction(title: NSLocalizedString("Toss Inbound Packets", comment: ""), style: .default, handler: { [weak self] _ in
            PollManager.shared.tossInboundNow { _ in
                self?.reloadAreas()
            }
        }))
        sheet.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel, handler: nil))

        if let popover = sheet.popoverPresentationController {
            popover.barButtonItem = navigationItem.rightBarButtonItem
        }
        present(sheet, animated: true, completion: nil)
    }

    private func promptAddArea() {
        let alert = UIAlertController(
            title: NSLocalizedString("Add Echo Area", comment: ""),
            message: NSLocalizedString("Enter the FidoNet echo area tag (e.g. FIDOTEST or RU.FIDONET).", comment: ""),
            preferredStyle: .alert
        )
        alert.addTextField { tf in
            tf.placeholder = "FIDOTEST"
            tf.autocapitalizationType = .allCharacters
            tf.autocorrectionType = .no
        }
        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: NSLocalizedString("Add", comment: ""), style: .default, handler: { [weak self] _ in
            guard let text = alert.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty else { return }
            MailStorage.shared.ensureAreaExists(tag: text)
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
        return areas.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "AreaCell")
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: "AreaCell")
        let area = areas[indexPath.row]

        cell.textLabel?.text = area.isNetmail
            ? NSLocalizedString("NETMAIL (Private Mail)", comment: "")
            : area.tag
        cell.textLabel?.font = area.unreadCount > 0
            ? UIFont.boldSystemFont(ofSize: 16)
            : UIFont.systemFont(ofSize: 16)

        if area.unreadCount > 0 {
            cell.detailTextLabel?.text = String(
                format: NSLocalizedString("%d unread • %d total", comment: ""),
                area.unreadCount,
                area.totalCount
            )
            cell.detailTextLabel?.textColor = view.tintColor
        } else {
            cell.detailTextLabel?.text = String(
                format: NSLocalizedString("%d message(s)", comment: ""),
                area.totalCount
            )
            if #available(iOS 13.0, *) {
                cell.detailTextLabel?.textColor = .secondaryLabel
            } else {
                cell.detailTextLabel?.textColor = .gray
            }
        }
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        let area = areas[indexPath.row]
        let listVC = MessageListViewController(areaTag: area.tag)
        navigationController?.pushViewController(listVC, animated: true)
    }

    override func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        return !areas[indexPath.row].isNetmail
    }

    override func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        if editingStyle == .delete {
            let area = areas[indexPath.row]
            MailStorage.shared.deleteArea(tag: area.tag)
            reloadAreas()
        }
    }
}
