//
//  MainViewController.swift
//  Aftershock
//
//  Created by Anatoly Vdovichev on 24/03/2019.
//  Copyright © 2019 ASVCorp. All rights reserved.
//
//  Home screen matching the AfterShock Android app layout:
//  ActionBar ([Icon] AfterShock + Settings sliders + overflow menu),
//  Mail & Echoes button row, live monospace console log, and bottom Poll uplink button.
//

import UIKit
import MobileCoreServices

class MainViewController: UIViewController, UIDocumentPickerDelegate {

    let logger: Logger = Logger.instance

    private var displayedLines: [String] = []
    private let mailButton = HoloButton(title: NSLocalizedString("Netmail", comment: ""))
    private let echoesButton = HoloButton(title: NSLocalizedString("Echoes", comment: ""))
    private let console = UITableView(frame: .zero, style: .plain)
    private let pollButton = HoloButton(title: NSLocalizedString("Poll uplink", comment: ""))

    override func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = AfterShockTheme.screenBackground

        setupActionBar()
        setupLayout()
        reloadConsole(animated: false)
        updateUnreadBadges()
        updatePollControls()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(logChanged),
            name: Notification.Name(Logger.NOTIFICATION_KEY),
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
            selector: #selector(mailUpdated),
            name: MailStorage.didUpdateNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(settingsChanged),
            name: GlobalSettings.settingsChangedNotification,
            object: nil
        )

        reloadConsole(animated: false)
        updateUnreadBadges()
        updatePollControls()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: - UI Setup

    private func setupActionBar() {
        AfterShockTheme.configureActionBar(for: self, title: "AfterShock", showBack: false)

        let overflowItem = UIBarButtonItem(
            image: AfterShockIcons.overflowMenuIcon(),
            style: .plain,
            target: self,
            action: #selector(overflowMenuTapped)
        )
        overflowItem.accessibilityLabel = NSLocalizedString("More options", comment: "")

        let settingsItem = UIBarButtonItem(
            image: AfterShockIcons.settingsSlidersIcon(),
            style: .plain,
            target: self,
            action: #selector(settingsTapped)
        )
        settingsItem.accessibilityLabel = NSLocalizedString("Settings", comment: "")

        navigationItem.rightBarButtonItems = [overflowItem, settingsItem]
    }

    private func setupLayout() {
        // Top Mail / Echoes button row
        let topButtonsStack = UIStackView(arrangedSubviews: [mailButton, echoesButton])
        topButtonsStack.axis = .horizontal
        topButtonsStack.distribution = .fillEqually
        topButtonsStack.spacing = 14
        topButtonsStack.translatesAutoresizingMaskIntoConstraints = false

        mailButton.addTarget(self, action: #selector(mailButtonTapped), for: .touchUpInside)
        echoesButton.addTarget(self, action: #selector(echoesButtonTapped), for: .touchUpInside)

        // Center console table
        console.backgroundColor = AfterShockTheme.screenBackground
        console.separatorStyle = .none
        console.dataSource = self
        console.delegate = self
        console.rowHeight = UITableView.automaticDimension
        console.estimatedRowHeight = 20
        console.contentInset = UIEdgeInsets(top: 6, left: 0, bottom: 6, right: 0)
        console.register(ConsoleLine.self, forCellReuseIdentifier: ConsoleLine.reuseIdentifier)
        console.translatesAutoresizingMaskIntoConstraints = false

        // Bottom Poll uplink button
        pollButton.addTarget(self, action: #selector(pollButtonTapped), for: .touchUpInside)
        pollButton.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(topButtonsStack)
        view.addSubview(console)
        view.addSubview(pollButton)

        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            topButtonsStack.topAnchor.constraint(equalTo: guide.topAnchor, constant: 12),
            topButtonsStack.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 12),
            topButtonsStack.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -12),
            topButtonsStack.heightAnchor.constraint(equalToConstant: 44),

            console.topAnchor.constraint(equalTo: topButtonsStack.bottomAnchor, constant: 10),
            console.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            console.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
            console.bottomAnchor.constraint(equalTo: pollButton.topAnchor, constant: -10),

            pollButton.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 10),
            pollButton.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -10),
            pollButton.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -10),
            pollButton.heightAnchor.constraint(equalToConstant: 46)
        ])
    }

    private func updateUnreadBadges() {
        let counts = MailStorage.shared.totalUnreadCounts()
        mailButton.unreadCount = counts.netmail
        echoesButton.unreadCount = counts.echoes
    }

    private func updatePollControls() {
        let state = PollManager.shared.state
        switch state {
        case .idle:
            pollButton.isBusy = false
            pollButton.setTitle(NSLocalizedString("Poll uplink", comment: ""), for: .normal)
            pollButton.isEnabled = true
        case .polling:
            pollButton.isBusy = true
            pollButton.setTitle(NSLocalizedString("Cancel", comment: ""), for: .normal)
            pollButton.isEnabled = true
        case .tossing:
            pollButton.isBusy = true
            pollButton.setTitle(NSLocalizedString("Tossing…", comment: ""), for: .normal)
            pollButton.isEnabled = false
        }
    }

    private func reloadConsole(animated: Bool) {
        console.estimatedRowHeight = max(20.0, AfterShockTheme.configuredFontSize + 6.0)
        displayedLines = logger.snapshot().map { $0.formattedLine }
        console.reloadData()
        scrollToLatestLog(animated: animated)
    }

    private func scrollToLatestLog(animated: Bool) {
        guard console.window != nil else { return }
        let rowCount = console.numberOfRows(inSection: 0)
        if rowCount > 0 {
            let lastIndex = IndexPath(row: rowCount - 1, section: 0)
            console.scrollToRow(at: lastIndex, at: .bottom, animated: animated)
        }
    }

    // MARK: - Actions

    @objc private func mailButtonTapped() {
        let netmailVC = MessageListViewController(areaTag: MailStorage.netmailTag)
        navigationController?.pushViewController(netmailVC, animated: true)
    }

    @objc private func echoesButtonTapped() {
        let echoesVC = AreasViewController()
        navigationController?.pushViewController(echoesVC, animated: true)
    }

    @objc private func settingsTapped() {
        let settingsVC = SettingsViewController()
        navigationController?.pushViewController(settingsVC, animated: true)
    }

    @objc private func overflowMenuTapped() {
        let sheet = UIAlertController(
            title: nil,
            message: nil,
            preferredStyle: .actionSheet
        )
        sheet.addAction(UIAlertAction(title: NSLocalizedString("Address Book", comment: ""), style: .default, handler: { [weak self] _ in
            let abVC = AddressBookViewController(mode: .manage)
            self?.navigationController?.pushViewController(abVC, animated: true)
        }))
        sheet.addAction(UIAlertAction(title: NSLocalizedString("Toss Inbound Packets", comment: ""), style: .default, handler: { _ in
            PollManager.shared.tossInboundNow()
        }))
        sheet.addAction(UIAlertAction(title: NSLocalizedString("Import .PKT or Mail Bundle", comment: ""), style: .default, handler: { [weak self] _ in
            self?.presentDocumentPicker()
        }))
        sheet.addAction(UIAlertAction(title: NSLocalizedString("Clear Console", comment: ""), style: .default, handler: { [weak self] _ in
            self?.logger.clear()
        }))
        sheet.addAction(UIAlertAction(title: NSLocalizedString("Settings", comment: ""), style: .default, handler: { [weak self] _ in
            self?.settingsTapped()
        }))
        sheet.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel, handler: nil))

        if let popover = sheet.popoverPresentationController {
            popover.barButtonItem = navigationItem.rightBarButtonItems?.first
        }
        present(sheet, animated: true, completion: nil)
    }

    @objc private func pollButtonTapped() {
        if PollManager.shared.state == .polling {
            PollManager.shared.cancelPoll()
            return
        }

        if GlobalSettings.instance.settings == nil {
            do {
                try SettingsHelper.retrieveSettings()
            } catch let error as SettingsHelper.SettingsError {
                let alert = UIAlertController(
                    title: NSLocalizedString("Configuration Required", comment: ""),
                    message: SettingsHelper.getErrorMessage(error: error),
                    preferredStyle: .alert
                )
                alert.addAction(UIAlertAction(title: NSLocalizedString("Open Settings", comment: ""), style: .default, handler: { [weak self] _ in
                    self?.settingsTapped()
                }))
                alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel, handler: nil))
                present(alert, animated: true, completion: nil)
                return
            } catch {
                // Handled below
            }
        }

        PollManager.shared.startPoll()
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
            updateUnreadBadges()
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

    // MARK: - Notifications

    @objc private func pollStateChanged() {
        DispatchQueue.main.async {
            self.updatePollControls()
            self.updateUnreadBadges()
        }
    }

    @objc private func mailUpdated() {
        DispatchQueue.main.async {
            self.updateUnreadBadges()
        }
    }

    @objc private func settingsChanged() {
        DispatchQueue.main.async {
            self.console.estimatedRowHeight = max(20.0, AfterShockTheme.configuredFontSize + 6.0)
            self.reloadConsole(animated: false)
        }
    }

    /// Update console with new log messages and auto-scroll to newest entry
    @objc func logChanged() {
        if Thread.isMainThread {
            reloadConsole(animated: false)
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.reloadConsole(animated: false)
            }
        }
    }
}

/// Console data source and console table view delegate
extension MainViewController: UITableViewDataSource, UITableViewDelegate {

    func tableView(_ tableView: UITableView,
                   numberOfRowsInSection section: Int) -> Int {
        return displayedLines.count
    }

    func tableView(_ tableView: UITableView,
                   cellForRowAt indexPath: IndexPath) -> UITableViewCell {

        let cell = tableView.dequeueReusableCell(
            withIdentifier: ConsoleLine.reuseIdentifier,
            for: indexPath
        ) as! ConsoleLine

        let fontSize = AfterShockTheme.configuredFontSize
        if indexPath.row >= 0 && indexPath.row < displayedLines.count {
            cell.setText(text: displayedLines[indexPath.row], fontSize: fontSize)
        } else {
            cell.setText(text: "", fontSize: fontSize)
        }
        return cell
    }
}
