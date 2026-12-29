//
//  AddressBookStorage.swift
//  Aftershock
//
//  Local FidoNet Address Book storage for nodes and points.
//

import Foundation

public enum AddressBookError: Error, LocalizedError, Equatable {
    case emptyName
    case invalidFTNAddress

    public var errorDescription: String? {
        switch self {
        case .emptyName:
            return NSLocalizedString("Contact name cannot be empty", comment: "")
        case .invalidFTNAddress:
            return NSLocalizedString("Invalid FidoNet node or point address", comment: "")
        }
    }
}

public struct AddressBookEntry: Codable, Equatable {
    public let id: String
    public var name: String
    public var ftnAddress: String
    public var systemName: String
    public var notes: String

    public init(
        id: String = UUID().uuidString,
        name: String,
        ftnAddress: String,
        systemName: String = "",
        notes: String = ""
    ) {
        self.id = id
        self.name = name
        self.ftnAddress = ftnAddress
        self.systemName = systemName
        self.notes = notes
    }

    public var parsedAddress: FTNAddress? {
        return try? FTNAddress(address: ftnAddress)
    }

    public var isPoint: Bool {
        return parsedAddress?.isPoint ?? false
    }

    public var displayAddress: String {
        return parsedAddress?.string4D ?? ftnAddress
    }
}

public final class AddressBookStorage {

    public static let shared = AddressBookStorage()
    public static let didUpdateNotification = Notification.Name("AftershockAddressBookDidUpdate")

    private let fileURL: URL
    private let accessQueue = DispatchQueue(label: "com.asvcorp.Aftershock.AddressBookStorage")
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(storageFileURL: URL? = nil) {
        if let customURL = storageFileURL {
            self.fileURL = customURL
        } else {
            self.fileURL = MailStorage.shared.rootDirectory
                .appendingPathComponent("addressbook.json", isDirectory: false)
        }
        self.encoder = JSONEncoder()
        self.encoder.outputFormatting = .prettyPrinted
        self.decoder = JSONDecoder()

        let parentDir = self.fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: parentDir, withIntermediateDirectories: true, attributes: nil)
    }

    public func getEntries() -> [AddressBookEntry] {
        return accessQueue.sync {
            return sortEntries(loadEntriesLocked())
        }
    }

    public func search(query: String) -> [AddressBookEntry] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let all = getEntries()
        guard !trimmed.isEmpty else { return all }
        return all.filter { entry in
            entry.name.lowercased().contains(trimmed)
                || entry.ftnAddress.lowercased().contains(trimmed)
                || entry.systemName.lowercased().contains(trimmed)
                || entry.notes.lowercased().contains(trimmed)
        }
    }

    public func find(byAddress address: String) -> AddressBookEntry? {
        guard let target = try? FTNAddress(address: address) else { return nil }
        return getEntries().first { entry in
            guard let parsed = entry.parsedAddress else { return false }
            return parsed.matches4D(target)
        }
    }

    /// Validates and saves (inserts or updates by `id`) a FidoNet address book entry.
    @discardableResult
    public func save(_ entry: AddressBookEntry) throws -> AddressBookEntry {
        let cleanName = entry.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else {
            throw AddressBookError.emptyName
        }
        let cleanAddr = entry.ftnAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        let parsed: FTNAddress
        do {
            parsed = try FTNAddress(address: cleanAddr)
        } catch {
            throw AddressBookError.invalidFTNAddress
        }

        let normalized = AddressBookEntry(
            id: entry.id,
            name: cleanName,
            ftnAddress: parsed.string4D,
            systemName: entry.systemName.trimmingCharacters(in: .whitespacesAndNewlines),
            notes: entry.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        )

        accessQueue.sync {
            var entries = loadEntriesLocked()
            if let idx = entries.firstIndex(where: { $0.id == normalized.id }) {
                entries[idx] = normalized
            } else {
                entries.append(normalized)
            }
            saveEntriesLocked(sortEntries(entries))
        }

        postUpdateNotification()
        return normalized
    }

    /// Convenience helper to add a sender or node if not already present (by 4D address + name).
    @discardableResult
    public func addIfMissing(name: String, ftnAddress: String, systemName: String = "", notes: String = "") throws -> AddressBookEntry {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let parsed = try FTNAddress(address: ftnAddress)
        if let existing = getEntries().first(where: {
            $0.parsedAddress?.matches4D(parsed) == true && $0.name.lowercased() == cleanName.lowercased()
        }) {
            return existing
        }
        return try save(AddressBookEntry(name: cleanName, ftnAddress: parsed.string4D, systemName: systemName, notes: notes))
    }

    public func delete(id: String) {
        accessQueue.sync {
            var entries = loadEntriesLocked()
            entries.removeAll { $0.id == id }
            saveEntriesLocked(entries)
        }
        postUpdateNotification()
    }

    // MARK: - Persistence Helpers

    private func loadEntriesLocked() -> [AddressBookEntry] {
        guard let data = try? Data(contentsOf: fileURL),
              let entries = try? decoder.decode([AddressBookEntry].self, from: data) else {
            return []
        }
        return entries
    }

    private func saveEntriesLocked(_ entries: [AddressBookEntry]) {
        if let data = try? encoder.encode(entries) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    private func sortEntries(_ entries: [AddressBookEntry]) -> [AddressBookEntry] {
        return entries.sorted { lhs, rhs in
            let cmp = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
            if cmp != .orderedSame {
                return cmp == .orderedAscending
            }
            return lhs.ftnAddress < rhs.ftnAddress
        }
    }

    private func postUpdateNotification() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: AddressBookStorage.didUpdateNotification, object: nil)
        }
    }
}
