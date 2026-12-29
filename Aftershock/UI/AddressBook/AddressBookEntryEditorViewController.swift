//
//  AddressBookEntryEditorViewController.swift
//  Aftershock
//
//  Form screen to add or edit a FidoNet node or point in the local address book.
//

import UIKit

final class AddressBookEntryEditorViewController: UITableViewController {

    private var existingId: String?
    private var nameValue: String
    private var addressValue: String
    private var systemValue: String
    private var notesValue: String
    private let onSaved: ((AddressBookEntry) -> Void)?

    private enum Row: Int, CaseIterable {
        case name
        case address
        case systemName
        case notes
    }

    init(entry: AddressBookEntry? = nil, prefillName: String = "", prefillAddress: String = "", onSaved: ((AddressBookEntry) -> Void)? = nil) {
        self.existingId = entry?.id
        self.nameValue = entry?.name ?? prefillName
        self.addressValue = entry?.ftnAddress ?? prefillAddress
        self.systemValue = entry?.systemName ?? ""
        self.notesValue = entry?.notes ?? ""
        self.onSaved = onSaved
        super.init(style: .grouped)
        self.title = entry == nil
            ? NSLocalizedString("New Address Book Entry", comment: "")
            : NSLocalizedString("Edit Contact", comment: "")
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = AfterShockTheme.screenBackground
        tableView.backgroundColor = AfterShockTheme.screenBackground
        tableView.separatorColor = AfterShockTheme.rowSeparator

        navigationItem.leftBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .cancel,
            target: self,
            action: #selector(cancelTapped)
        )
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .save,
            target: self,
            action: #selector(saveTapped)
        )

        tableView.keyboardDismissMode = .interactive
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 64
        tableView.register(AddressBookFormCell.self, forCellReuseIdentifier: AddressBookFormCell.reuseIdentifier)
    }

    @objc private func cancelTapped() {
        dismiss(animated: true, completion: nil)
    }

    @objc private func saveTapped() {
        view.endEditing(true)
        let entry = AddressBookEntry(
            id: existingId ?? UUID().uuidString,
            name: nameValue,
            ftnAddress: addressValue,
            systemName: systemValue,
            notes: notesValue
        )
        do {
            let saved = try AddressBookStorage.shared.save(entry)
            dismiss(animated: true) { [weak self] in
                self?.onSaved?(saved)
            }
        } catch {
            let alert = UIAlertController(
                title: NSLocalizedString("Invalid Entry", comment: ""),
                message: error.localizedDescription,
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default, handler: nil))
            present(alert, animated: true, completion: nil)
        }
    }

    // MARK: - Table View

    override func numberOfSections(in tableView: UITableView) -> Int {
        return 1
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return Row.allCases.count
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        return NSLocalizedString("Enter a valid FidoNet node address (e.g. 2:292/854) or point address (e.g. 2:292/854.1).", comment: "")
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: AddressBookFormCell.reuseIdentifier, for: indexPath) as! AddressBookFormCell
        guard let row = Row(rawValue: indexPath.row) else { return cell }

        switch row {
        case .name:
            cell.configure(
                title: NSLocalizedString("Sysop / Recipient Name", comment: ""),
                value: nameValue,
                placeholder: NSLocalizedString("e.g. John Doe or AreaFix", comment: ""),
                keyboardType: .default,
                autocapitalization: .words
            ) { [weak self] text in
                self?.nameValue = text
            }
        case .address:
            cell.configure(
                title: NSLocalizedString("FidoNet Address (Node / Point)", comment: ""),
                value: addressValue,
                placeholder: "e.g. 2:292/854 or 2:292/854.1",
                keyboardType: .numbersAndPunctuation,
                autocapitalization: .none
            ) { [weak self] text in
                self?.addressValue = text
            }
        case .systemName:
            cell.configure(
                title: NSLocalizedString("Station / BBS Name", comment: ""),
                value: systemValue,
                placeholder: NSLocalizedString("Optional", comment: ""),
                keyboardType: .default,
                autocapitalization: .sentences
            ) { [weak self] text in
                self?.systemValue = text
            }
        case .notes:
            cell.configure(
                title: NSLocalizedString("Notes", comment: ""),
                value: notesValue,
                placeholder: NSLocalizedString("Optional", comment: ""),
                keyboardType: .default,
                autocapitalization: .sentences
            ) { [weak self] text in
                self?.notesValue = text
            }
        }
        return cell
    }
}

private final class AddressBookFormCell: UITableViewCell, UITextFieldDelegate {

    static let reuseIdentifier = "AddressBookFormCell"

    private let titleLabel = UILabel()
    private let textField = UITextField()
    private var onChanged: ((String) -> Void)?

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
        textField.autocorrectionType = .no
        textField.spellCheckingType = .no
        textField.clearButtonMode = .whileEditing
        textField.returnKeyType = .done
        textField.delegate = self
        textField.addTarget(self, action: #selector(editingChanged), for: .editingChanged)
        textField.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(titleLabel)
        contentView.addSubview(textField)

        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 8),
            titleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            titleLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),

            textField.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 4),
            textField.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            textField.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            textField.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -10),
            textField.heightAnchor.constraint(greaterThanOrEqualToConstant: 26)
        ])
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
        onChanged: @escaping (String) -> Void
    ) {
        titleLabel.text = title
        textField.text = value
        textField.attributedPlaceholder = NSAttributedString(
            string: placeholder,
            attributes: [.foregroundColor: AfterShockTheme.secondaryText]
        )
        textField.keyboardType = keyboardType
        textField.autocapitalizationType = autocapitalization
        self.onChanged = onChanged
    }

    @objc private func editingChanged() {
        onChanged?(textField.text ?? "")
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }
}
