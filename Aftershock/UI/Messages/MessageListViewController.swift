//
//  MessageListViewController.swift
//  Aftershock
//
//  Displays messages in a FidoNet Netmail or Echomail area.
//

import UIKit

final class MessageListViewController: UITableViewController {

    private let areaTag: String
    private var messages: [StoredMessage] = []

    init(areaTag: String) {
        self.areaTag = areaTag
        super.init(style: .plain)
        self.title = areaTag
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        let composeItem = UIBarButtonItem(
            barButtonSystemItem: .compose,
            target: self,
            action: #selector(composeTapped)
        )
        let readAllItem = UIBarButtonItem(
            title: NSLocalizedString("Read All", comment: ""),
            style: .plain,
            target: self,
            action: #selector(markAllReadTapped)
        )
        navigationItem.rightBarButtonItems = [composeItem, readAllItem]

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(reloadMessages),
            name: MailStorage.didUpdateNotification,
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

    @objc private func reloadMessages() {
        messages = MailStorage.shared.getMessages(inArea: areaTag).reversed()
        tableView.reloadData()

        if messages.isEmpty {
            let label = UILabel()
            label.text = NSLocalizedString("No messages in this area yet.\nTap Compose to write a message or poll your boss node.", comment: "")
            label.numberOfLines = 0
            label.textAlignment = .center
            label.font = UIFont.systemFont(ofSize: 15)
            if #available(iOS 13.0, *) {
                label.textColor = .secondaryLabel
            } else {
                label.textColor = .gray
            }
            tableView.backgroundView = label
        } else {
            tableView.backgroundView = nil
        }
    }

    @objc private func composeTapped() {
        let composeVC = ComposeMessageViewController(areaTag: areaTag, replyTo: nil)
        let nav = UINavigationController(rootViewController: composeVC)
        present(nav, animated: true, completion: nil)
    }

    @objc private func markAllReadTapped() {
        MailStorage.shared.markAllRead(inArea: areaTag)
        reloadMessages()
    }

    // MARK: - UITableViewDataSource & Delegate

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return messages.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "MessageCell")
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: "MessageCell")
        let msg = messages[indexPath.row]

        let prefix: String
        if msg.isOutbound {
            prefix = msg.isSent
                ? NSLocalizedString("[Sent] ", comment: "")
                : NSLocalizedString("[Outbox] ", comment: "")
        } else if !msg.isRead {
            prefix = "● "
        } else {
            prefix = ""
        }

        cell.textLabel?.text = "\(prefix)\(msg.subject)"
        cell.textLabel?.font = msg.isRead
            ? UIFont.systemFont(ofSize: 15)
            : UIFont.boldSystemFont(ofSize: 15)
        cell.detailTextLabel?.text = "\(msg.fromName) (\(msg.fromAddress)) → \(msg.toName) • \(msg.dateString)"
        if #available(iOS 13.0, *) {
            cell.detailTextLabel?.textColor = .secondaryLabel
        } else {
            cell.detailTextLabel?.textColor = .gray
        }
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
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
