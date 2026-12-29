//
//  AddressBookViewController.swift
//  Aftershock
//
//  Local FidoNet Address Book screen supporting full contact management (Nodes & Points)
//  and modal recipient selection from the message editor.
//

import UIKit

final class AddressBookViewController: UITableViewController, UISearchResultsUpdating {

    enum Mode {
        case manage
        case select(onSelect: (AddressBookEntry) -> Void)
    }

    private enum FilterScope: Int {
        case all = 0
        case nodes = 1
        case points = 2
    }

    private let mode: Mode
    private var allEntries: [AddressBookEntry] = []
    private var filteredEntries: [AddressBookEntry] = []
    private var filterScope: FilterScope = .all

    private let searchController = UISearchController(searchResultsController: nil)
    private let scopeControl = UISegmentedControl(items: [
        NSLocalizedString("All", comment: ""),
        NSLocalizedString("Nodes", comment: ""),
        NSLocalizedString("Points", comment: "")
    ])

    private var isSelectionMode: Bool {
        if case .select = mode { return true }
        return false
    }

    private var quickBossEntry: AddressBookEntry? {
        guard isSelectionMode, let settings = GlobalSettings.instance.settings else { return nil }
        return AddressBookEntry(
            id: "quick-boss",
            name: "Sysop",
            ftnAddress: settings.uplinkFtnAddress.string4D,
            systemName: settings.uplinkInetAddress,
            notes: NSLocalizedString("Configured Boss Node", comment: "")
        )
    }

    init(mode: Mode = .manage) {
        self.mode = mode
        super.init(style: .plain)
        self.title = isSelectionMode
            ? NSLocalizedString("Select Node or Point", comment: "")
            : NSLocalizedString("Address Book", comment: "")
    }

    required init?(coder aDecoder: NSCoder) {
        self.mode = .manage
        super.init(coder: aDecoder)
        self.title = NSLocalizedString("Address Book", comment: "")
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = AfterShockTheme.listBackground
        tableView.backgroundColor = AfterShockTheme.listBackground
        tableView.separatorColor = AfterShockTheme.rowSeparator

        if isSelectionMode {
            navigationItem.leftBarButtonItem = UIBarButtonItem(
                barButtonSystemItem: .cancel,
                target: self,
                action: #selector(cancelPickerTapped)
            )
            navigationItem.rightBarButtonItem = UIBarButtonItem(
                image: AfterShockIcons.addIcon(),
                style: .plain,
                target: self,
                action: #selector(addEntryTapped)
            )
        } else {
            AfterShockTheme.configureActionBar(
                for: self,
                title: NSLocalizedString("Address Book", comment: ""),
                showBack: true
            )
            let addItem = UIBarButtonItem(
                image: AfterShockIcons.addIcon(),
                style: .plain,
                target: self,
                action: #selector(addEntryTapped)
            )
            let addBossItem = UIBarButtonItem(
                title: NSLocalizedString("Add Boss", comment: ""),
                style: .plain,
                target: self,
                action: #selector(addConfiguredBossTapped)
            )
            navigationItem.rightBarButtonItems = [addItem, addBossItem]
        }

        setupSearchAndFilter()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(reloadEntries),
            name: AddressBookStorage.didUpdateNotification,
            object: nil
        )

        reloadEntries()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        reloadEntries()
    }

    private func setupSearchAndFilter() {
        searchController.searchResultsUpdater = self
        searchController.obscuresBackgroundDuringPresentation = false
        searchController.searchBar.placeholder = NSLocalizedString("Search name, node, or point…", comment: "")
        navigationItem.searchController = searchController
        navigationItem.hidesSearchBarWhenScrolling = false
        definesPresentationContext = true

        scopeControl.selectedSegmentIndex = 0
        scopeControl.addTarget(self, action: #selector(scopeChanged), for: .valueChanged)
        scopeControl.translatesAutoresizingMaskIntoConstraints = false

        let headerView = UIView(frame: CGRect(x: 0, y: 0, width: view.bounds.width, height: 48))
        headerView.addSubview(scopeControl)
        NSLayoutConstraint.activate([
            scopeControl.leadingAnchor.constraint(equalTo: headerView.leadingAnchor, constant: 16),
            scopeControl.trailingAnchor.constraint(equalTo: headerView.trailingAnchor, constant: -16),
            scopeControl.centerYAnchor.constraint(equalTo: headerView.centerYAnchor)
        ])
        tableView.tableHeaderView = headerView
    }

    // MARK: - Data Loading & Filtering

    @objc private func reloadEntries() {
        allEntries = AddressBookStorage.shared.getEntries()
        applyFilters()
    }

    @objc private func scopeChanged() {
        filterScope = FilterScope(rawValue: scopeControl.selectedSegmentIndex) ?? .all
        applyFilters()
    }

    private func applyFilters() {
        let query = searchController.searchBar.text ?? ""
        var list = query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? allEntries
            : AddressBookStorage.shared.search(query: query)

        switch filterScope {
        case .all:
            break
        case .nodes:
            list = list.filter { !$0.isPoint }
        case .points:
            list = list.filter { $0.isPoint }
        }

        filteredEntries = list
        tableView.reloadData()
        updateEmptyState()
    }

    private func updateEmptyState() {
        if filteredEntries.isEmpty && quickBossEntry == nil {
            let label = UILabel()
            label.text = NSLocalizedString("No FidoNet nodes or points saved yet.\nTap + to add a node or point.", comment: "")
            label.numberOfLines = 0
            label.textAlignment = .center
            label.font = UIFont.systemFont(ofSize: 15)
            label.textColor = AfterShockTheme.secondaryText
            tableView.backgroundView = label
        } else {
            tableView.backgroundView = nil
        }
    }

    // MARK: - Actions

    @objc private func cancelPickerTapped() {
        dismiss(animated: true, completion: nil)
    }

    @objc private func addEntryTapped() {
        let editor = AddressBookEntryEditorViewController { [weak self] saved in
            guard let self = self else { return }
            self.reloadEntries()
            if case .select(let onSelect) = self.mode {
                self.dismiss(animated: true) {
                    onSelect(saved)
                }
            }
        }
        let nav = AfterShockNavigationController(rootViewController: editor)
        present(nav, animated: true, completion: nil)
    }

    @objc private func addConfiguredBossTapped() {
        guard let settings = GlobalSettings.instance.settings else {
            let alert = UIAlertController(
                title: NSLocalizedString("No Boss Node Configured", comment: ""),
                message: NSLocalizedString("Configure your Boss Node in Settings first.", comment: ""),
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default, handler: nil))
            present(alert, animated: true, completion: nil)
            return
        }

        let editor = AddressBookEntryEditorViewController(
            entry: nil,
            prefillName: "Sysop",
            prefillAddress: settings.uplinkFtnAddress.string4D
        ) { [weak self] _ in
            self?.reloadEntries()
        }
        let nav = AfterShockNavigationController(rootViewController: editor)
        present(nav, animated: true, completion: nil)
    }

    private func presentActions(for entry: AddressBookEntry, at indexPath: IndexPath) {
        let sheet = UIAlertController(
            title: "\(entry.name) (\(entry.displayAddress))",
            message: entry.systemName.isEmpty ? nil : entry.systemName,
            preferredStyle: .actionSheet
        )
        sheet.addAction(UIAlertAction(title: NSLocalizedString("Write Netmail", comment: ""), style: .default, handler: { [weak self] _ in
            let composeVC = ComposeMessageViewController(
                areaTag: MailStorage.netmailTag,
                replyTo: nil,
                initialRecipient: entry
            )
            let nav = AfterShockNavigationController(rootViewController: composeVC)
            self?.present(nav, animated: true, completion: nil)
        }))
        sheet.addAction(UIAlertAction(title: NSLocalizedString("Edit Contact", comment: ""), style: .default, handler: { [weak self] _ in
            let editor = AddressBookEntryEditorViewController(entry: entry) { _ in
                self?.reloadEntries()
            }
            let nav = AfterShockNavigationController(rootViewController: editor)
            self?.present(nav, animated: true, completion: nil)
        }))
        sheet.addAction(UIAlertAction(title: NSLocalizedString("Copy FTN Address", comment: ""), style: .default, handler: { _ in
            UIPasteboard.general.string = entry.displayAddress
        }))
        sheet.addAction(UIAlertAction(title: NSLocalizedString("Delete", comment: ""), style: .destructive, handler: { [weak self] _ in
            AddressBookStorage.shared.delete(id: entry.id)
            self?.reloadEntries()
        }))
        sheet.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel, handler: nil))

        if let popover = sheet.popoverPresentationController, let cell = tableView.cellForRow(at: indexPath) {
            popover.sourceView = cell
            popover.sourceRect = cell.bounds
        }
        present(sheet, animated: true, completion: nil)
    }

    // MARK: - UISearchResultsUpdating

    func updateSearchResults(for searchController: UISearchController) {
        applyFilters()
    }

    // MARK: - UITableViewDataSource & Delegate

    private var hasQuickBossSection: Bool {
        return quickBossEntry != nil
    }

    override func numberOfSections(in tableView: UITableView) -> Int {
        return hasQuickBossSection ? 2 : 1
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        if hasQuickBossSection {
            if section == 0 {
                return NSLocalizedString("Boss Node (from Settings)", comment: "")
            }
            return NSLocalizedString("Address Book", comment: "")
        }
        return nil
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if hasQuickBossSection && section == 0 {
            return 1
        }
        return filteredEntries.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "AddressBookCell")
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: "AddressBookCell")

        cell.backgroundColor = AfterShockTheme.listBackground
        cell.contentView.backgroundColor = AfterShockTheme.listBackground
        let selectedBg = UIView()
        selectedBg.backgroundColor = AfterShockTheme.cellSelected
        cell.selectedBackgroundView = selectedBg

        let entry: AddressBookEntry
        if hasQuickBossSection && indexPath.section == 0, let boss = quickBossEntry {
            entry = boss
        } else {
            entry = filteredEntries[indexPath.row]
        }

        let badge = entry.isPoint
            ? NSLocalizedString("Point", comment: "")
            : NSLocalizedString("Node", comment: "")

        cell.textLabel?.text = "\(entry.name) — \(entry.displayAddress)"
        cell.textLabel?.font = UIFont.systemFont(ofSize: 16, weight: .medium)
        cell.textLabel?.textColor = AfterShockTheme.primaryText

        var detailParts = ["[\(badge)]"]
        if !entry.systemName.isEmpty {
            detailParts.append(entry.systemName)
        }
        if !entry.notes.isEmpty {
            detailParts.append(entry.notes)
        }
        cell.detailTextLabel?.text = detailParts.joined(separator: " • ")
        cell.detailTextLabel?.textColor = AfterShockTheme.secondaryText
        cell.accessoryType = isSelectionMode ? .none : .disclosureIndicator
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)

        let entry: AddressBookEntry
        if hasQuickBossSection && indexPath.section == 0, let boss = quickBossEntry {
            entry = boss
        } else {
            entry = filteredEntries[indexPath.row]
        }

        switch mode {
        case .select(let onSelect):
            dismiss(animated: true) {
                onSelect(entry)
            }
        case .manage:
            presentActions(for: entry, at: indexPath)
        }
    }

    override func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        if hasQuickBossSection && indexPath.section == 0 {
            return false
        }
        return !isSelectionMode
    }

    override func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        if editingStyle == .delete {
            let entry = filteredEntries[indexPath.row]
            AddressBookStorage.shared.delete(id: entry.id)
            reloadEntries()
        }
    }
}
