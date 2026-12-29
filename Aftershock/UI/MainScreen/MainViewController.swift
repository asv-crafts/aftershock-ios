//
//  ViewController.swift
//  Aftershock
//
//  Created by Anatoly Vdovichev on 24/03/2019.
//  Copyright © 2019 ASVCorp. All rights reserved.
//

import UIKit

class MainViewController: UIViewController {

    @IBOutlet weak var console: UITableView!

    let logger: Logger = Logger.instance

    private let statusHeaderLabel = UILabel()
    private let activityIndicator = UIActivityIndicatorView(style: .gray)
    private var pollButton: UIBarButtonItem!
    private var tossButton: UIBarButtonItem!
    private var clearButton: UIBarButtonItem!

    override func viewDidLoad() {
        super.viewDidLoad()

        title = NSLocalizedString("Console", comment: "")

        if #available(iOS 13.0, *) {
            view.backgroundColor = .systemBackground
            console.backgroundColor = .systemBackground
            activityIndicator.style = .medium
        }

        console.dataSource = self
        console.delegate = self
        console.rowHeight = UITableView.automaticDimension
        console.estimatedRowHeight = 22

        setupNavigationBar()
        setupStatusHeader()
        updateStatusHeader()
        updatePollControls()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(self.logChanged),
            name: Notification.Name(Logger.NOTIFICATION_KEY),
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(self.pollStateChanged),
            name: PollManager.stateChangedNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(self.statusContextChanged),
            name: GlobalSettings.settingsChangedNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(self.statusContextChanged),
            name: MailStorage.didUpdateNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(self.statusContextChanged),
            name: PollScheduler.scheduleChangedNotification,
            object: nil
        )

        console.reloadData()
        updateStatusHeader()
        updatePollControls()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: - UI Setup

    private func setupNavigationBar() {
        pollButton = UIBarButtonItem(
            title: NSLocalizedString("Poll", comment: ""),
            style: .done,
            target: self,
            action: #selector(pollButtonTapped)
        )
        let spinnerItem = UIBarButtonItem(customView: activityIndicator)
        navigationItem.rightBarButtonItems = [pollButton, spinnerItem]

        tossButton = UIBarButtonItem(
            title: NSLocalizedString("Toss", comment: ""),
            style: .plain,
            target: self,
            action: #selector(tossButtonTapped)
        )
        clearButton = UIBarButtonItem(
            title: NSLocalizedString("Clear", comment: ""),
            style: .plain,
            target: self,
            action: #selector(clearButtonTapped)
        )
        navigationItem.leftBarButtonItems = [tossButton, clearButton]
    }

    private func setupStatusHeader() {
        let headerContainer = UIView(frame: CGRect(x: 0, y: 0, width: view.bounds.width, height: 64))
        if #available(iOS 13.0, *) {
            headerContainer.backgroundColor = .secondarySystemBackground
            statusHeaderLabel.textColor = .secondaryLabel
        } else {
            headerContainer.backgroundColor = UIColor(white: 0.95, alpha: 1.0)
            statusHeaderLabel.textColor = .darkGray
        }

        statusHeaderLabel.font = UIFont(name: "Menlo-Regular", size: 11) ?? UIFont.systemFont(ofSize: 11)
        statusHeaderLabel.numberOfLines = 3
        statusHeaderLabel.translatesAutoresizingMaskIntoConstraints = false
        headerContainer.addSubview(statusHeaderLabel)

        let tap = UITapGestureRecognizer(target: self, action: #selector(statusHeaderTapped))
        headerContainer.addGestureRecognizer(tap)

        NSLayoutConstraint.activate([
            statusHeaderLabel.topAnchor.constraint(equalTo: headerContainer.topAnchor, constant: 8),
            statusHeaderLabel.leadingAnchor.constraint(equalTo: headerContainer.leadingAnchor, constant: 12),
            statusHeaderLabel.trailingAnchor.constraint(equalTo: headerContainer.trailingAnchor, constant: -12),
            statusHeaderLabel.bottomAnchor.constraint(equalTo: headerContainer.bottomAnchor, constant: -8)
        ])

        console.tableHeaderView = headerContainer
    }

    private func updateStatusHeader() {
        let outCount = MailStorage.shared.outboundCount()
        let inCount = MailStorage.shared.inboundCount()

        if let settings = GlobalSettings.instance.settings, let primary = settings.primaryAddress {
            let line1 = String(
                format: NSLocalizedString("Node: %@ → Boss: %@", comment: ""),
                primary.string4D,
                settings.uplinkFtnAddress.string4D
            )
            let line2 = String(
                format: NSLocalizedString("Binkp: %@:%d | Out: %d In: %d", comment: ""),
                settings.uplinkInetAddress,
                settings.uplinkInetPort,
                outCount,
                inCount
            )
            if settings.autoPollEnabled, let nextDate = PollScheduler.shared.nextScheduledPollDate {
                let fmt = DateFormatter()
                fmt.dateFormat = "HH:mm"
                let line3 = String(
                    format: NSLocalizedString("Auto-poll: ON (next at %@)", comment: ""),
                    fmt.string(from: nextDate)
                )
                statusHeaderLabel.text = "\(line1)\n\(line2)\n\(line3)"
            } else {
                statusHeaderLabel.text = "\(line1)\n\(line2)"
            }
        } else {
            statusHeaderLabel.text = NSLocalizedString("Not configured — tap here or open Settings to set your FidoNet node & boss.", comment: "")
        }
    }

    private func updatePollControls() {
        let state = PollManager.shared.state
        switch state {
        case .idle:
            activityIndicator.stopAnimating()
            pollButton.title = NSLocalizedString("Poll", comment: "")
            pollButton.isEnabled = true
            tossButton.isEnabled = true
        case .polling:
            activityIndicator.startAnimating()
            pollButton.title = NSLocalizedString("Cancel", comment: "")
            pollButton.isEnabled = true
            tossButton.isEnabled = false
        case .tossing:
            activityIndicator.startAnimating()
            pollButton.title = NSLocalizedString("Tossing…", comment: "")
            pollButton.isEnabled = false
            tossButton.isEnabled = false
        }
    }

    // MARK: - Actions

    @objc private func statusHeaderTapped() {
        tabBarController?.selectedIndex = 3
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
                    self?.tabBarController?.selectedIndex = 3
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

    @objc private func tossButtonTapped() {
        PollManager.shared.tossInboundNow()
    }

    @objc private func clearButtonTapped() {
        logger.clear()
    }

    @objc private func pollStateChanged() {
        DispatchQueue.main.async {
            self.updatePollControls()
            self.updateStatusHeader()
        }
    }

    @objc private func statusContextChanged() {
        DispatchQueue.main.async {
            self.updateStatusHeader()
        }
    }

    /// Update console with new log messages and auto-scroll to newest entry
    @objc func logChanged() {
        DispatchQueue.main.async {
            self.console.reloadData()
            let count = self.logger.count
            if count > 0 {
                let lastIndex = IndexPath(row: count - 1, section: 0)
                self.console.scrollToRow(at: lastIndex, at: .bottom, animated: false)
            }
        }
    }
}

/// Console data source and console table view delegate
extension MainViewController: UITableViewDataSource, UITableViewDelegate {

    func tableView(_ tableView: UITableView,
                   numberOfRowsInSection section: Int) -> Int {
        return logger.count
    }

    func tableView(_ tableView: UITableView,
                   cellForRowAt indexPath: IndexPath) -> UITableViewCell {

        let cell = tableView.dequeueReusableCell(
            withIdentifier: "ConsoleLine",
            for: indexPath
        ) as! ConsoleLine

        if let message = logger.getMessage(index: indexPath.row) {
            cell.setText(text: message.formattedLine)
        } else {
            cell.setText(text: "")
        }
        return cell
    }
}
