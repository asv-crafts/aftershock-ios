//
//  ScheduledPollTimesViewController.swift
//  Aftershock
//
//  Manages the list of daily scheduled times (HH:mm) for automatic FidoNet boss polling,
//  with native UIDatePicker editing and quick schedule presets.
//

import UIKit

final class ScheduledPollTimesViewController: UITableViewController {

    private var times: [ScheduledPollTime]
    private let onChanged: ([ScheduledPollTime]) -> Void

    private enum Section: Int, CaseIterable {
        case times
        case presets
    }

    init(times: [ScheduledPollTime], onChanged: @escaping ([ScheduledPollTime]) -> Void) {
        self.times = Array(Set(times)).sorted()
        self.onChanged = onChanged
        super.init(style: .grouped)
        self.title = NSLocalizedString("Scheduled Poll Times", comment: "")
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = AfterShockTheme.screenBackground
        tableView.backgroundColor = AfterShockTheme.screenBackground
        tableView.separatorColor = AfterShockTheme.rowSeparator

        AfterShockTheme.configureActionBar(
            for: self,
            title: NSLocalizedString("Scheduled Poll Times", comment: ""),
            showBack: true
        )

        navigationItem.rightBarButtonItem = UIBarButtonItem(
            image: AfterShockIcons.addIcon(),
            style: .plain,
            target: self,
            action: #selector(addTimeTapped)
        )
    }

    // MARK: - Actions

    @objc private func addTimeTapped() {
        let pickerVC = PollTimePickerViewController(initialTime: ScheduledPollTime(hour: 12, minute: 0)) { [weak self] chosen in
            guard let self = self else { return }
            self.times = Array(Set(self.times + [chosen])).sorted()
            self.notifyAndReload()
        }
        let nav = AfterShockNavigationController(rootViewController: pickerVC)
        present(nav, animated: true, completion: nil)
    }

    private func editTime(at index: Int) {
        let existing = times[index]
        let pickerVC = PollTimePickerViewController(initialTime: existing) { [weak self] chosen in
            guard let self = self else { return }
            var updated = self.times
            updated.remove(at: index)
            updated.append(chosen)
            self.times = Array(Set(updated)).sorted()
            self.notifyAndReload()
        }
        let nav = AfterShockNavigationController(rootViewController: pickerVC)
        present(nav, animated: true, completion: nil)
    }

    private func applyPreset(_ strings: [String]) {
        let parsed = strings.compactMap { ScheduledPollTime(string: $0) }
        times = Array(Set(parsed)).sorted()
        notifyAndReload()
    }

    private func notifyAndReload() {
        onChanged(times)
        tableView.reloadData()
    }

    // MARK: - UITableViewDataSource

    override func numberOfSections(in tableView: UITableView) -> Int {
        return Section.allCases.count
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        guard let sec = Section(rawValue: section) else { return 0 }
        switch sec {
        case .times:
            return max(1, times.count)
        case .presets:
            return 3
        }
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        guard let sec = Section(rawValue: section) else { return nil }
        switch sec {
        case .times:
            return NSLocalizedString("Daily Poll Schedule (24h)", comment: "")
        case .presets:
            return NSLocalizedString("Quick Presets", comment: "")
        }
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        guard let sec = Section(rawValue: section) else { return nil }
        if sec == .times {
            return NSLocalizedString("Tap + to add a time, tap a time to adjust it, or swipe left to delete. Remember to tap Save in Settings after making changes.", comment: "")
        }
        return NSLocalizedString("Scheduled polls run automatically while Aftershock is open and via iOS Background App Refresh when in the background.", comment: "")
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard let sec = Section(rawValue: indexPath.section) else { return UITableViewCell() }

        switch sec {
        case .times:
            let cell = UITableViewCell(style: .default, reuseIdentifier: "TimeCell")
            cell.backgroundColor = AfterShockTheme.groupedCellBackground
            let selectedBg = UIView()
            selectedBg.backgroundColor = AfterShockTheme.cellSelected
            cell.selectedBackgroundView = selectedBg
            if times.isEmpty {
                cell.textLabel?.text = NSLocalizedString("No poll times configured", comment: "")
                cell.textLabel?.textColor = AfterShockTheme.secondaryText
                cell.selectionStyle = .none
            } else {
                cell.textLabel?.text = times[indexPath.row].formatted
                cell.textLabel?.textColor = AfterShockTheme.primaryText
                cell.textLabel?.font = UIFont.monospacedDigitSystemFont(ofSize: 18, weight: .medium)
                cell.accessoryType = .disclosureIndicator
            }
            return cell

        case .presets:
            let cell = UITableViewCell(style: .subtitle, reuseIdentifier: "PresetCell")
            cell.backgroundColor = AfterShockTheme.groupedCellBackground
            let selectedBg = UIView()
            selectedBg.backgroundColor = AfterShockTheme.cellSelected
            cell.selectedBackgroundView = selectedBg
            cell.textLabel?.textColor = AfterShockTheme.primaryText
            switch indexPath.row {
            case 0:
                cell.textLabel?.text = NSLocalizedString("Morning & Evening", comment: "")
                cell.detailTextLabel?.text = "08:00, 20:00"
            case 1:
                cell.textLabel?.text = NSLocalizedString("Every 6 Hours", comment: "")
                cell.detailTextLabel?.text = "00:00, 06:00, 12:00, 18:00"
            default:
                cell.textLabel?.text = NSLocalizedString("Every 4 Hours", comment: "")
                cell.detailTextLabel?.text = "00:00, 04:00, 08:00, 12:00, 16:00, 20:00"
            }
            cell.detailTextLabel?.textColor = AfterShockTheme.secondaryText
            return cell
        }
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard let sec = Section(rawValue: indexPath.section) else { return }

        switch sec {
        case .times:
            guard !times.isEmpty else { return }
            editTime(at: indexPath.row)
        case .presets:
            switch indexPath.row {
            case 0:
                applyPreset(["08:00", "20:00"])
            case 1:
                applyPreset(["00:00", "06:00", "12:00", "18:00"])
            default:
                applyPreset(["00:00", "04:00", "08:00", "12:00", "16:00", "20:00"])
            }
        }
    }

    override func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        return indexPath.section == Section.times.rawValue && !times.isEmpty
    }

    override func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        if editingStyle == .delete && indexPath.section == Section.times.rawValue && !times.isEmpty {
            times.remove(at: indexPath.row)
            notifyAndReload()
        }
    }
}

// MARK: - Native UIDatePicker Modal

private final class PollTimePickerViewController: UIViewController {

    private let initialTime: ScheduledPollTime?
    private let onSelect: (ScheduledPollTime) -> Void
    private let datePicker = UIDatePicker()

    init(initialTime: ScheduledPollTime?, onSelect: @escaping (ScheduledPollTime) -> Void) {
        self.initialTime = initialTime
        self.onSelect = onSelect
        super.init(nibName: nil, bundle: nil)
        self.title = NSLocalizedString("Select Poll Time", comment: "")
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
            barButtonSystemItem: .done,
            target: self,
            action: #selector(doneTapped)
        )

        datePicker.datePickerMode = .time
        if #available(iOS 13.4, *) {
            datePicker.preferredDatePickerStyle = .wheels
        }
        datePicker.translatesAutoresizingMaskIntoConstraints = false

        if let initial = initialTime {
            var comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
            comps.hour = initial.hour
            comps.minute = initial.minute
            if let date = Calendar.current.date(from: comps) {
                datePicker.date = date
            }
        }

        view.addSubview(datePicker)
        NSLayoutConstraint.activate([
            datePicker.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            datePicker.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])
    }

    @objc private func cancelTapped() {
        dismiss(animated: true, completion: nil)
    }

    @objc private func doneTapped() {
        let comps = Calendar.current.dateComponents([.hour, .minute], from: datePicker.date)
        if let selected = ScheduledPollTime(hour: comps.hour ?? 8, minute: comps.minute ?? 0) {
            dismiss(animated: true) { [weak self] in
                self?.onSelect(selected)
            }
        } else {
            dismiss(animated: true, completion: nil)
        }
    }
}
